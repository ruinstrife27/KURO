import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory, File, HttpException;

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_audio/just_audio.dart';
import 'package:kuro_music/models/song_model.dart';
import 'package:kuro_music/providers/account_options_provider.dart';
import 'package:kuro_music/providers/library_provider.dart';
import 'package:kuro_music/providers/player_provider.dart';
import 'package:kuro_music/providers/settings_provider.dart';
import 'package:kuro_music/services/account_bridge.dart';
import 'package:kuro_music/services/chunked_youtube_audio_source.dart';
import 'package:kuro_music/services/download_failure.dart';
import 'package:kuro_music/services/music_service.dart';
import 'package:kuro_music/services/rate_aware_youtube_http_client.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:kuro_music/services/stream_preloader.dart';
import 'package:kuro_music/services/web_remix_player_client.dart';
import 'package:kuro_music/services/youtube_access.dart';
import 'package:kuro_music/services/youtube_ejs_solver.dart';
import 'package:kuro_music/services/youtube_stream_fetcher.dart';
import 'package:kuro_music/services/yt_account.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/screens/settings_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_explode_dart/js_challenge.dart'
    show JSChallengeType, modules;
import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    hide SearchFilter;

import 'support/fake_account_cookies.dart';

SongModel _song(String id, {String title = 'Track', String artist = 'Artist'}) =>
    SongModel(
      id: id,
      title: '$title $id',
      artist: artist,
      thumbnailUrl: '',
      duration: const Duration(minutes: 3),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({'kuro_smart_radio': false});
    StorageService().resetForTesting();
    YoutubeAccessMonitor.instance.clear();
  });

  tearDown(() {
    YoutubeAccessMonitor.instance.clear();
  });

  group('RateAwareYoutubeHttpClient', () {
    test('429 arms anonymous cooldown and blocks internal StreamClient retries', () async {
      var now = DateTime(2026, 12, 11, 20, 0);
      var networkCalls = 0;
      final inner = MockClient((request) async {
        networkCalls++;
        return http.Response('Too many requests', 429, request: request);
      });

      final client = RateAwareYoutubeHttpClient(
        inner: inner,
        clock: () => now,
        cooldown: const Duration(seconds: 60),
      );
      final yt = YoutubeExplode(httpClient: client);
      addTearDown(yt.close);

      await expectLater(
        yt.videos.streamsClient.getManifest(
          'UrIiLvg58SY',
          ytClients: [YoutubeApiClient.androidSdkless],
          requireWatchPage: false,
        ),
        throwsA(isA<RequestLimitExceededException>()),
      );

      expect(
        networkCalls,
        1,
        reason:
            'StreamClient retry() must not send extra HTTP requests once 429 arms cooldown',
      );
      expect(client.isAnonymousRateLimited, isTrue);

      now = now.add(const Duration(seconds: 61));
      expect(client.isAnonymousRateLimited, isFalse);
    });

    test('google.com/sorry redirect arms cooldown', () async {
      var now = DateTime(2026, 12, 11, 20, 0);
      final inner = MockClient.streaming((request, bodyStream) async {
        final sorryRequest = http.Request(
          'GET',
          Uri.parse('https://www.google.com/sorry/index?continue=https://youtube.com'),
        );
        return http.StreamedResponse(
          const Stream<List<int>>.empty(),
          200,
          request: sorryRequest,
        );
      });

      final client = RateAwareYoutubeHttpClient(
        inner: inner,
        clock: () => now,
      );
      addTearDown(client.close);

      await client.get(Uri.parse('https://www.youtube.com/watch?v=UrIiLvg58SY'));
      expect(client.isAnonymousRateLimited, isTrue);
    });

    test('anonymous cooldown does not block authenticated requests, and probe clears on 200', () async {
      var now = DateTime(2026, 12, 11, 20, 0);
      var allowSuccess = false;
      final seenAuth = <bool>[];
      final inner = MockClient((request) async {
        final hasAuth = request.headers.containsKey('Authorization');
        seenAuth.add(hasAuth);
        if (!hasAuth && !allowSuccess) {
          return http.Response('rate limited', 429);
        }
        return http.Response('ok', 200);
      });

      final client = RateAwareYoutubeHttpClient(
        inner: inner,
        clock: () => now,
      );
      addTearDown(client.close);

      // 1. Anonymous request hits 429 -> arms anonymous cooldown.
      await client.post(Uri.parse('https://www.youtube.com/youtubei/v1/player'));
      expect(client.isAnonymousRateLimited, isTrue);

      // 2. Subsequent anonymous request is short-circuited locally.
      await expectLater(
        client.post(Uri.parse('https://www.youtube.com/youtubei/v1/player')),
        throwsA(isA<RequestLimitExceededException>()),
      );
      expect(seenAuth, [false]);

      // 3. Authenticated request still passes through.
      final authedRes = await client.post(
        Uri.parse('https://www.youtube.com/youtubei/v1/player'),
        headers: {'Authorization': 'SAPISIDHASH 123_abc'},
      );
      expect(authedRes.statusCode, 200);
      expect(seenAuth, [false, true]);

      // 4. Fresh anonymous probe succeeds and clears anonymous cooldown.
      allowSuccess = true;
      client.allowOneFreshAnonymousProbe();
      final probeRes = await client.post(
        Uri.parse('https://www.youtube.com/youtubei/v1/player'),
      );
      expect(probeRes.statusCode, 200);
      expect(client.isAnonymousRateLimited, isFalse);
    });
  });

  group('MusicService rate-limit & authenticated fallback', () {
    test('stops on first 429, arms cooldown, skips Tier 5 search, and lookupFresh bypasses cooldown', () async {
      var now = DateTime(2026, 12, 11, 20, 0);
      final monitor = YoutubeAccessMonitor(clock: () => now);
      var directCalls = 0;
      var accountCalls = 0;

      final service = MusicService.testable(
        accessMonitor: monitor,
        clock: () => now,
      );
      service.directResolveForTesting = (id) async {
        directCalls++;
        throw RequestLimitExceededException('rate limited');
      };
      // Signed out -> no fallback headers.
      service.fallbackAccountHeaders = () async => null;
      service.accountResolveForTesting = (id) async {
        accountCalls++;
        return ['https://account.invalid/$id'];
      };

      final first = await service.resolveAudioStreamCandidates(
        'UrIiLvg58SY',
        title: 'More Than Words',
        artist: 'Extreme',
      );
      expect(first, isEmpty);
      expect(directCalls, 1);
      expect(accountCalls, 0);
      expect(service.isRateLimited, isTrue);
      expect(service.lastBlockFor('UrIiLvg58SY'), YoutubeBlockKind.rateLimited);
      expect(monitor.blockCount, 1);

      // Next automatic/background resolution skips direct lookup during cooldown.
      final second = await service.resolveAudioStreamCandidates(
        'anotherId123',
        title: 'Another Song',
        artist: 'Artist',
      );
      expect(second, isEmpty);
      expect(directCalls, 1, reason: 'cooldown skips direct call');
      expect(service.lastBlockFor('anotherId123'), YoutubeBlockKind.rateLimited);

      // lookupFresh probes live despite active cooldown.
      await service.lookupFresh('UrIiLvg58SY');
      expect(directCalls, 2);
      expect(monitor.state, YoutubeAccess.blocked);
    });

    test('uses signed-in account fallback when direct lookup is rate-limited and toggle is on', () async {
      var now = DateTime(2026, 12, 11, 20, 0);
      final monitor = YoutubeAccessMonitor(clock: () => now);
      var directCalls = 0;
      var accountCalls = 0;

      final service = MusicService.testable(
        accessMonitor: monitor,
        clock: () => now,
      );
      service.directResolveForTesting = (id) async {
        directCalls++;
        throw RequestLimitExceededException('rate limited');
      };
      service.fallbackAccountHeaders = () async => {
        'Cookie': 'SAPISID=abc',
        'Authorization': 'SAPISIDHASH 1_deadbeef',
      };
      service.accountResolveForTesting = (id) async {
        accountCalls++;
        return ['https://stream.invalid/authed/$id'];
      };

      final urls = await service.resolveAudioStreamCandidates(
        'UrIiLvg58SY',
        title: 'More Than Words',
        artist: 'Extreme',
      );

      expect(urls, ['https://stream.invalid/authed/UrIiLvg58SY']);
      expect(directCalls, 1);
      expect(accountCalls, 1);
      expect(monitor.state, YoutubeAccess.working);
      expect(service.lastBlockFor('UrIiLvg58SY'), isNull);
    });

    test('uses signed-in account fallback on bot check as well', () async {
      final monitor = YoutubeAccessMonitor();
      final service = MusicService.testable(accessMonitor: monitor);
      service.directResolveForTesting = (id) async =>
          throw VideoUnplayableException("Sign in to confirm you're not a bot");
      service.fallbackAccountHeaders = () async => {'Authorization': 'SAPISIDHASH 1_ok'};
      service.accountResolveForTesting = (id) async => ['https://stream.invalid/bot/$id'];

      final urls = await service.resolveAudioStreamCandidates('UrIiLvg58SY');
      expect(urls, ['https://stream.invalid/bot/UrIiLvg58SY']);
      expect(monitor.state, YoutubeAccess.working);
    });

    test('searchSongs prefers YtMusicNextClient before HTML scraping', () async {
      var requests = 0;
      final nextClient = YtMusicNextClient(
        retryDelay: Duration.zero,
        httpClient: MockClient((request) async {
          requests++;
          if (request.method == 'GET') {
            return http.Response(
              '<html><script>ytcfg.set({"INNERTUBE_API_KEY":"k","INNERTUBE_CONTEXT_CLIENT_VERSION":"1.1","VISITOR_DATA":"v"});</script></html>',
              200,
            );
          }
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'contents': {
                  'tabbedSearchResultsRenderer': {
                    'tabs': [
                      {
                        'tabRenderer': {
                          'content': {
                            'sectionListRenderer': {
                              'contents': [
                                {
                                  'musicShelfRenderer': {
                                    'contents': [
                                      {
                                        'musicResponsiveListItemRenderer': {
                                          'playlistItemData': {
                                            'videoId': 'UrIiLvg58SY',
                                          },
                                          'flexColumns': [
                                            {
                                              'musicResponsiveListItemFlexColumnRenderer': {
                                                'text': {
                                                  'runs': [
                                                    {'text': 'More Than Words'},
                                                  ],
                                                },
                                              },
                                            },
                                            {
                                              'musicResponsiveListItemFlexColumnRenderer': {
                                                'text': {
                                                  'runs': [
                                                    {'text': 'Extreme'},
                                                    {'text': ' • '},
                                                    {'text': '5:34'},
                                                  ],
                                                },
                                              },
                                            },
                                          ],
                                        },
                                      },
                                    ],
                                  },
                                },
                              ],
                            },
                          },
                        },
                      },
                    ],
                  },
                },
              }),
            ),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final service = MusicService.testable(searchClient: nextClient);
      final songs = await service.searchSongs('More Than Words');

      expect(songs, hasLength(1));
      expect(songs.first.id, 'UrIiLvg58SY');
      expect(songs.first.title, 'More Than Words');
      expect(requests, 2, reason: 'config GET + InnerTube search POST');
    });
  });

  group('AccountOptions, AccountBridge, and Settings toggle', () {
    test('streamFallbackWithAccount defaults true, persists, and gates fallbackPlayerHeaders', () async {
      final cookies = FakeAccountCookies(value: FakeAccountCookies.signedIn);
      final account = YtAccountProvider(cookies: cookies, observeLifecycle: false);
      await account.refresh();

      final options = AccountOptions();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(options.streamFallbackWithAccount, isTrue);

      final library = LibraryProvider();
      await library.loadLibraryData();
      final music = MusicService.testable();
      final bridge = AccountBridge(music: music)..bind(account, options, library);

      addTearDown(() {
        account.dispose();
        options.dispose();
        library.dispose();
      });

      expect((await bridge.fallbackPlayerHeaders())?['X-Origin'], AccountBridge.playerOrigin);
      expect(await music.fallbackAccountHeaders?.call(), isNotNull);

      await options.setStreamFallbackWithAccount(false);
      expect(await bridge.fallbackPlayerHeaders(), isNull);

      // Persisted across a fresh instance.
      final reloaded = AccountOptions();
      addTearDown(reloaded.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(reloaded.streamFallbackWithAccount, isFalse);
    });

    testWidgets('Settings shows Stream fallback with my account switch when signed in', (
      tester,
    ) async {
      final account = YtAccountProvider(
        cookies: FakeAccountCookies(value: FakeAccountCookies.signedIn),
      );
      addTearDown(account.dispose);
      await tester.runAsync(account.refresh);

      final options = AccountOptions();
      addTearDown(options.dispose);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));

      final library = LibraryProvider();
      addTearDown(library.dispose);
      await tester.runAsync(library.loadLibraryData);

      final settings = SettingsProvider();
      addTearDown(settings.dispose);

      final player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (s, i, p) async => true,
          loadStallTimeout: const Duration(hours: 1),
          setSkipSilence: (on) async {},
        ),
      );
      addTearDown(player.dispose);

      tester.view.physicalSize = const Size(390, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<PlayerProvider>.value(value: player),
            ChangeNotifierProvider<LibraryProvider>.value(value: library),
            ChangeNotifierProvider<YtAccountProvider>.value(value: account),
            ChangeNotifierProvider<AccountOptions>.value(value: options),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Radio').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Stream fallback with my account'), findsOneWidget);
      await tester.ensureVisible(find.text('Stream fallback with my account'));
      await tester.tap(find.text('Stream fallback with my account'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(options.streamFallbackWithAccount, isFalse);
    });
  });

  group('StreamPreloader and PlayerProvider rate-limit handling', () {
    test('StreamPreloader stops warming new songs while blocked', () async {
      var blocked = false;
      final calls = <String>[];
      final completers = <String, Completer<List<String>>>{};
      final preloader = StreamPreloader(
        resolve: (id) {
          calls.add(id);
          return (completers[id] = Completer<List<String>>()).future;
        },
        isBlocked: () => blocked,
        maxConcurrent: 1,
      );

      preloader.warm(['s1', 's2', 's3']);
      expect(calls, ['s1']);

      blocked = true;
      completers['s1']!.complete(const []);
      await pumpEventQueue();

      expect(calls, ['s1'], reason: 'waiting s2/s3 dropped once blocked');

      preloader.warm(['s4']);
      expect(calls, ['s1']);
    });

    test('PlayerProvider stops auto-skipping on rate limit and surfaces advice', () async {
      final calls = <String>[];
      final player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (song, isStale, progress) async {
            calls.add(song.id);
            return false;
          },
          isOnline: () async => true,
          hasLocalCopy: (id) async => false,
          recoveryDelays: const [Duration(milliseconds: 20)],
          loadStallTimeout: const Duration(hours: 1),
          youtubeBlock: () => YoutubeBlockKind.rateLimited,
        ),
      );
      addTearDown(player.dispose);
      await pumpEventQueue();

      await player.playSong(
        _song('s1'),
        newQueue: [_song('s1'), _song('s2'), _song('s3')],
      );
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(
        calls,
        ['s1'],
        reason: 'must not auto-skip or auto-retry across online tracks during rate limit',
      );
      expect(player.currentSong?.id, 's1');
      expect(player.recoveryAttempts, 0);
      expect(player.errorMessage, contains('Too many requests'));
      expect(player.errorMessage, contains('Wi-Fi'));
    });

    test('PlayerProvider jumps to a locally saved song when YouTube is rate-limited', () async {
      final calls = <String>[];
      final player = PlayerProvider(
        hooks: PlayerTestHooks(
          loadAudio: (song, isStale, progress) async {
            calls.add(song.id);
            return song.id == 's3';
          },
          isOnline: () async => true,
          hasLocalCopy: (id) async => id == 's3',
          recoveryDelays: const [],
          loadStallTimeout: const Duration(hours: 1),
          youtubeBlock: () => YoutubeBlockKind.rateLimited,
        ),
      );
      addTearDown(player.dispose);
      await pumpEventQueue();

      await player.playSong(
        _song('s1'),
        newQueue: [_song('s1'), _song('s2'), _song('s3')],
      );

      expect(calls, ['s1', 's3']);
      expect(player.currentSong?.id, 's3');
      expect(player.errorMessage, isNull);
    });
  });

  group('googlevideo HEAD probe & ChunkedYoutubeAudioSource', () {
    test('rewrites HEAD to googlevideo.com into Range bytes=0-0 GET and maps 206 to 200', () async {
      final seen = <({String method, String? range})>[];
      final inner = MockClient((request) async {
        seen.add((method: request.method, range: request.headers['Range']));
        if (request.method == 'HEAD') {
          return http.Response('forbidden', 403, request: request);
        }
        return http.Response(
          'x',
          206,
          request: request,
          headers: {'content-range': 'bytes 0-0/4137148'},
        );
      });

      final client = RateAwareYoutubeHttpClient(inner: inner);
      addTearDown(client.close);

      final res = await client.head(
        Uri.parse('https://rr1---sn-test.googlevideo.com/videoplayback?itag=140'),
      );
      expect(res.statusCode, 200);
      expect(res.headers['content-length'], '4137148');
      expect(seen, [(method: 'GET', range: 'bytes=0-0')]);
    });

    test('preserves 403 when googlevideo.com rejects Range probe too', () async {
      final inner = MockClient((request) async {
        return http.Response('forbidden', 403, request: request);
      });
      final client = RateAwareYoutubeHttpClient(inner: inner);
      addTearDown(client.close);

      final res = await client.head(
        Uri.parse('https://rr1---sn-test.googlevideo.com/videoplayback?itag=140'),
      );
      expect(res.statusCode, 403);
    });

    test('isChunkedCandidate and audioSourceFor select chunked proxy only for adaptive googlevideo URLs', () {
      const adaptiveUrl =
          'https://rr1---sn-abc.googlevideo.com/videoplayback?itag=140&clen=4137148&mime=audio%2Fmp4';
      expect(ChunkedYoutubeAudioSource.isChunkedCandidate(Uri.parse(adaptiveUrl)), isTrue);
      expect(
        ChunkedYoutubeAudioSource.isChunkedCandidate(
          Uri.parse('https://manifest.googlevideo.com/api/manifest/hls_variant/playlist.m3u8?clen=123'),
        ),
        isFalse,
      );
      expect(
        ChunkedYoutubeAudioSource.isChunkedCandidate(
          Uri.parse('https://backend.example.com/audio?id=UrIiLvg58SY&clen=123'),
        ),
        isFalse,
      );

      final nativeSource = ChunkedYoutubeAudioSource.audioSourceFor(adaptiveUrl, isWeb: false);
      expect(nativeSource, isA<ChunkedYoutubeAudioSource>());
      expect((nativeSource as ChunkedYoutubeAudioSource).totalBytes, 4137148);
      expect(nativeSource.contentType, 'audio/mp4');

      final webSource = ChunkedYoutubeAudioSource.audioSourceFor(adaptiveUrl, isWeb: true);
      expect(webSource, isA<UriAudioSource>());
    });

    test('streams payload in bounded chunks and supports seek offsets', () async {
      final payload = List<int>.generate(10, (i) => i + 1);
      final ranges = <String?>[];
      final source = ChunkedYoutubeAudioSource(
        Uri.parse('https://rr1---sn-abc.googlevideo.com/videoplayback?itag=140&clen=10'),
        totalBytes: payload.length,
        contentType: 'audio/mp4',
        chunkSize: 4,
        clientFactory: () => MockClient((request) async {
          final range = request.headers['Range'];
          ranges.add(range);
          final match = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(range ?? '');
          final start = int.parse(match!.group(1)!);
          final end = int.parse(match.group(2)!);
          return http.Response.bytes(
            payload.sublist(start, end + 1),
            206,
            request: request,
          );
        }),
      );

      // Full stream from byte 0
      final resFull = await source.request(0, null);
      final fullBytes = <int>[];
      await for (final chunk in resFull.stream) {
        fullBytes.addAll(chunk);
      }
      expect(fullBytes, payload);
      expect(ranges, ['bytes=0-3', 'bytes=4-7', 'bytes=8-9']);
      expect(resFull.offset, 0);
      expect(resFull.contentLength, 10);

      // Seek from offset 4
      ranges.clear();
      final resSeek = await source.request(4, null);
      final seekBytes = <int>[];
      await for (final chunk in resSeek.stream) {
        seekBytes.addAll(chunk);
      }
      expect(seekBytes, payload.sublist(4));
      expect(ranges, ['bytes=4-7', 'bytes=8-9']);
      expect(resSeek.offset, 4);
      expect(resSeek.contentLength, 6);
    });

    test('fails fast when first chunk returns HTTP 403', () async {
      final source = ChunkedYoutubeAudioSource(
        Uri.parse('https://rr1---sn-abc.googlevideo.com/videoplayback?itag=140&clen=10'),
        totalBytes: 10,
        contentType: 'audio/mp4',
        chunkSize: 4,
        clientFactory: () => MockClient((request) async {
          return http.Response('forbidden', 403, request: request);
        }),
      );

      await expectLater(source.request(0, null), throwsA(isA<HttpException>()));
    });
  });

  group('YoutubeEjsSolver, WebRemixPlayerClient & safe downloads', () {
    test('YoutubeEjsSolver loads modules once, caches player preprocessing, and solves n + sig', () async {
      final dir = await Directory.systemTemp.createTemp('kuro_ejs_test');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      var modulesReady = false;
      final players = <String>{};
      var evalCalls = 0;
      const playerUrl = 'https://www.youtube.com/s/player/rev1/base.js';

      final solver = YoutubeEjsSolver(
        cacheDirectory: () async => dir,
        evalJs: (script) async {
          evalCalls++;
          if (script.contains('globalThis.__kuroModulesReady = (typeof jsc')) {
            modulesReady = true;
            return jsonEncode({'ok': true});
          }
          if (!modulesReady) {
            return jsonEncode({'needModules': true});
          }
          if (script.contains('preprocessed_player: pre')) {
            if (!players.contains(playerUrl)) {
              return jsonEncode({'needPlayer': true});
            }
            return jsonEncode({
              'ok': true,
              'value': {
                'type': 'result',
                'responses': [
                  {
                    'type': 'result',
                    'data': {'n2': 'solved_n2'},
                  },
                ],
              },
            });
          }
          players.add(playerUrl);
          return jsonEncode({
            'ok': true,
            'value': {
              'type': 'result',
              'responses': [
                {
                  'type': 'result',
                  'data': {'n1': 'solved_n1', 's1': 'solved_s1'},
                },
              ],
            },
          });
        },
      );
      solver.primePlayerScript(playerUrl, 'var _yt_player={};');

      // Seed disk module cache matching expected sha256 so no GitHub download runs.
      final libHash = modules['lib']!['hash']!;
      final coreHash = modules['core']!['hash']!;
      final cacheId = sha1.convert(utf8.encode('${libHash}_$coreHash')).toString().substring(0, 12);
      const fakeModules = 'globalThis.jsc = () => {};';
      await File('${dir.path}/kuro_ejs_mod_$cacheId.js').writeAsString(fakeModules);
      await File('${dir.path}/kuro_ejs_mod_$cacheId.sha256')
          .writeAsString(sha256.convert(utf8.encode(fakeModules)).toString());

      final first = await solver.solveBulk(playerUrl, {
        JSChallengeType.n: ['n1'],
        JSChallengeType.sig: ['s1'],
      });
      expect(first, {'n1': 'solved_n1', 's1': 'solved_s1'});

      // Second solve reuses preprocessed player in JS RAM (only 1 eval call).
      final beforeSecond = evalCalls;
      final second = await solver.solveBulk(playerUrl, {
        JSChallengeType.n: ['n2'],
      });
      expect(second, {'n2': 'solved_n2'});
      expect(evalCalls - beforeSecond, 1);

      // Repeated challenge hits Dart cache without invoking JS at all.
      final beforeCached = evalCalls;
      expect(await solver.solve(playerUrl, JSChallengeType.n, 'n1'), 'solved_n1');
      expect(evalCalls, beforeCached);
    });

    test('WebRemixPlayerClient extracts STS, reloads on stale session, and decodes itag 18 + sig', () async {
      var playerFetches = 0;
      var readyChecks = 0;
      const playerUrl = 'https://www.youtube.com/s/player/rev2/base.js';

      final mockHttp = MockClient((request) async {
        if (request.url.host == 'music.youtube.com' && request.url.path == '/') {
          return http.Response(
            '<html>"jsUrl":"/s/player/rev2/base.js","visitorData":"vd123"</html>',
            200,
            request: request,
          );
        }
        if (request.url.toString() == playerUrl) {
          return http.Response(
            'var cfg={signatureTimestamp:20795};',
            200,
            request: request,
          );
        }
        if (request.url.path == '/youtubei/v1/player') {
          playerFetches++;
          if (playerFetches == 1) {
            return http.Response(
              jsonEncode({
                'playabilityStatus': {
                  'status': 'UNPLAYABLE',
                  'reason': 'The page needs to be reloaded.',
                },
              }),
              200,
              request: request,
            );
          }
          return http.Response(
            jsonEncode({
              'playabilityStatus': {'status': 'OK'},
              'streamingData': {
                'formats': [
                  {
                    'itag': 18,
                    'url': 'https://rr1---sn-abc.googlevideo.com/videoplayback?itag=18&n=rawN',
                    'mimeType': 'video/mp4; codecs="avc1.42001E, mp4a.40.2"',
                    'bitrate': 500000,
                  },
                ],
                'adaptiveFormats': [
                  {
                    'itag': 140,
                    'signatureCipher':
                        's=rawSig&sp=sig&url=${Uri.encodeComponent('https://rr1---sn-abc.googlevideo.com/videoplayback?itag=140&clen=4000&n=rawN')}',
                    'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                    'bitrate': 128000,
                    'contentLength': '4000',
                  },
                ],
              },
            }),
            200,
            request: request,
          );
        }
        return http.Response('not found', 404, request: request);
      });

      final dir = await Directory.systemTemp.createTemp('kuro_remix_test');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final libHash = modules['lib']!['hash']!;
      final coreHash = modules['core']!['hash']!;
      final cacheId = sha1.convert(utf8.encode('${libHash}_$coreHash')).toString().substring(0, 12);
      const fakeModules = 'globalThis.jsc = () => {};';
      await File('${dir.path}/kuro_ejs_mod_$cacheId.js').writeAsString(fakeModules);
      await File('${dir.path}/kuro_ejs_mod_$cacheId.sha256')
          .writeAsString(sha256.convert(utf8.encode(fakeModules)).toString());

      final solver = YoutubeEjsSolver(
        cacheDirectory: () async => dir,
        evalJs: (script) async {
          if (script.contains('"ready"')) {
            readyChecks++;
            return jsonEncode({'ok': true, 'value': 'ready'});
          }
          if (script.contains('__kuroModulesReady =')) {
            return jsonEncode({'ok': true});
          }
          return jsonEncode({
            'ok': true,
            'value': {
              'type': 'result',
              'responses': [
                {
                  'type': 'result',
                  'data': {'rawN': 'cleanN', 'rawSig': 'cleanSig'},
                },
              ],
            },
          });
        },
      );

      final client = WebRemixPlayerClient(httpClient: mockHttp, solver: solver);
      final res = await client.resolve('Ki4rXdpvCOw');

      expect(readyChecks, 1);
      expect(playerFetches, 2);
      expect(res.muxed, hasLength(1));
      expect(res.muxed.first.tag, 18);
      expect(res.muxed.first.url.queryParameters['n'], 'cleanN');
      expect(res.audioOnly, hasLength(1));
      expect(res.audioOnly.first.tag, 140);
      expect(res.audioOnly.first.url.queryParameters['n'], 'cleanN');
      expect(res.audioOnly.first.url.queryParameters['sig'], 'cleanSig');
    });

    test('YoutubeStreamFetcher supports full itag 18 GET, resume Range, and bounded adaptive chunks without /watch', () async {
      final fullPayload = List<int>.generate(20, (i) => i);
      final requests = <({String? range, String path})>[];
      http.Client factory() => MockClient((request) async {
            requests.add((range: request.headers['Range'], path: request.url.path));
            final range = request.headers['Range'];
            if (range == null) {
              return http.Response.bytes(fullPayload, 200, request: request);
            }
            if (range == 'bytes=8-') {
              return http.Response.bytes(fullPayload.sublist(8), 206, request: request);
            }
            final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(range);
            if (m == null) return http.Response('bad', 400, request: request);
            final s = int.parse(m.group(1)!);
            final e = int.parse(m.group(2)!);
            return http.Response.bytes(fullPayload.sublist(s, e + 1), 206, request: request);
          });

      // Progressive itag 18 (no clen) -> plain GET + resume Range
      final itag18 = Uri.parse('https://rr1---sn-abc.googlevideo.com/videoplayback?itag=18');
      final gotFull = <int>[];
      await for (final c in YoutubeStreamFetcher.fetchBytes(itag18, clientFactory: factory)) {
        gotFull.addAll(c);
      }
      expect(gotFull, fullPayload);

      final gotResume = <int>[];
      await for (final c in YoutubeStreamFetcher.fetchBytes(itag18, start: 8, clientFactory: factory)) {
        gotResume.addAll(c);
      }
      expect(gotResume, fullPayload.sublist(8));

      // Adaptive URL (clen present) -> strictly bounded Range chunks
      requests.clear();
      final adaptive = Uri.parse('https://rr1---sn-abc.googlevideo.com/videoplayback?itag=140&clen=20');
      final gotAdaptive = <int>[];
      await for (final c in YoutubeStreamFetcher.fetchBytes(
        adaptive,
        chunkSize: 6,
        clientFactory: factory,
      )) {
        gotAdaptive.addAll(c);
      }
      expect(gotAdaptive, fullPayload);
      expect(requests.map((r) => r.range), ['bytes=0-5', 'bytes=6-11', 'bytes=12-17', 'bytes=18-19']);
    });

    test('StorageService downloads itag 18 via WEB_REMIX and autoCacheTrack avoids /watch 429 blockstorms', () async {
      final home = await Directory.systemTemp.createTemp('kuro_storage_fix_test');
      addTearDown(() async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              null,
            );
        if (await home.exists()) await home.delete(recursive: true);
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => home.path,
          );

      final songBytes = List<int>.generate(25000, (i) => i % 251);
      final watchedPaths = <String>[];
      final httpMock = MockClient((request) async {
        watchedPaths.add(request.url.path);
        if (request.url.host == 'music.youtube.com' && request.url.path == '/') {
          return http.Response(
            '<html>"jsUrl":"/s/player/rev3/base.js","signatureTimestamp":20795</html>',
            200,
            request: request,
          );
        }
        if (request.url.path == '/youtubei/v1/player') {
          return http.Response(
            jsonEncode({
              'playabilityStatus': {'status': 'OK'},
              'streamingData': {
                'formats': [
                  {
                    'itag': 18,
                    'url': 'https://rr1---sn-abc.googlevideo.com/videoplayback?itag=18&n=enc',
                    'mimeType': 'video/mp4',
                    'bitrate': 500000,
                  },
                ],
                'adaptiveFormats': [
                  {
                    'itag': 140,
                    'url': 'https://rr1---sn-abc.googlevideo.com/videoplayback?itag=140&clen=25000&n=enc',
                    'mimeType': 'audio/mp4',
                    'bitrate': 128000,
                    'contentLength': '25000',
                  },
                ],
              },
            }),
            200,
            request: request,
          );
        }
        if (request.method == 'HEAD' && request.url.queryParameters['itag'] == '18') {
          return http.Response(
            '',
            200,
            request: request,
            headers: {'content-length': '${songBytes.length}'},
          );
        }
        if (request.url.queryParameters['itag'] == '18') {
          return http.Response.bytes(songBytes, 200, request: request);
        }
        return http.Response('forbidden', 403, request: request);
      });

      final solver = YoutubeEjsSolver(
        evalJs: (script) async {
          if (script.contains('"ready"')) return jsonEncode({'ok': true, 'value': 'ready'});
          if (script.contains('__kuroModulesReady =')) return jsonEncode({'ok': true});
          return jsonEncode({
            'ok': true,
            'value': {
              'type': 'result',
              'responses': [
                {'type': 'result', 'data': {'enc': 'dec'}},
              ],
            },
          });
        },
        httpClient: httpMock,
        cacheDirectory: () async => home,
      );
      final libHash = modules['lib']!['hash']!;
      final coreHash = modules['core']!['hash']!;
      final cacheId = sha1.convert(utf8.encode('${libHash}_$coreHash')).toString().substring(0, 12);
      const fakeModules = 'globalThis.jsc = () => {};';
      await File('${home.path}/kuro_ejs_mod_$cacheId.js').writeAsString(fakeModules);
      await File('${home.path}/kuro_ejs_mod_$cacheId.sha256')
          .writeAsString(sha256.convert(utf8.encode(fakeModules)).toString());
      solver.primePlayerScript('https://www.youtube.com/s/player/rev3/base.js', 'var x;');

      final storage = StorageService();
      storage.webRemixClientForTesting = WebRemixPlayerClient(
        httpClient: httpMock,
        solver: solver,
      );
      storage.httpClientFactoryForTesting = () => httpMock;

      // 1. Batch / offline download prefers itag 18 and saves complete file cleanly.
      final path = await storage.downloadSong(songId: 'Ki4rXdpvCOw');
      expect(path, isNotNull);
      expect(await File(path!).readAsBytes(), songBytes);
      expect(watchedPaths.contains('/watch'), isFalse);

      // 2. autoCacheTrack failing an adaptive 403 falls through to itag 18 cleanly without poisoning YoutubeAccessMonitor.
      await storage.autoCacheTrack(
        'N3Qz5P-YMdk',
        preferredStreamUrl: 'https://rr1---sn-abc.googlevideo.com/videoplayback?itag=140&clen=25000',
      );
      expect(YoutubeAccessMonitor.instance.state, isNot(YoutubeAccess.blocked));

      // 3. saveStreamResumably deletes partial bytes on DownloadFailure.blocked (HTTP 403)
      // instead of returning ResumableOutcome.kept and halting fallback streams.
      final reasons = <DownloadFailure>[];
      final partDir = Directory('${home.path}/partial_test')..createSync();
      final blocked = await storage.saveStreamResumably(
        dir: partDir,
        songId: 'blk1',
        tag: '140',
        totalBytes: 1000,
        canResume: true,
        open: (start) async* {
          yield List<int>.filled(400, 1);
          throw HttpException(
            'Upstream chunk returned HTTP 403',
            uri: Uri.parse('https://rr1---sn-abc.googlevideo.com/videoplayback'),
          );
        },
        cancelled: () => false,
        note: reasons.add,
      );
      expect(blocked.outcome, ResumableOutcome.failed);
      expect(reasons, [DownloadFailure.blocked]);
      expect(partDir.listSync(), isEmpty);

      // 4. MusicService prefers WebRemix muxed itag 18 first and exposes peekCachedStreamUrl.
      final music = MusicService.testable(
        webRemixClient: WebRemixPlayerClient(httpClient: httpMock, solver: solver),
      );
      final urls = await music.resolveAudioStreamCandidates('freshRemix1');
      expect(urls.first, contains('itag=18'));
      expect(urls.first, contains('n=dec'));
      expect(music.peekCachedStreamUrl('freshRemix1'), urls.first);
      music.forgetStream('freshRemix1');
      expect(music.peekCachedStreamUrl('freshRemix1'), isNull);

      // 5. StorageService still resolves WEB_REMIX itag 18 even if YoutubeAccessMonitor
      // previously recorded HTTP 403 blocks (as long as no 429 cooldown is active).
      YoutubeAccessMonitor.instance.recordBlock(
        'Stream',
        YoutubeBlockKind.forbidden,
        'HTTP 403',
      );
      YoutubeAccessMonitor.instance.recordBlock(
        'Stream',
        YoutubeBlockKind.forbidden,
        'HTTP 403',
      );
      expect(YoutubeAccessMonitor.instance.state, YoutubeAccess.blocked);
      final after403Path = await storage.downloadSong(songId: 'm02-RHN_hQE');
      expect(after403Path, isNotNull);
      expect(await File(after403Path!).readAsBytes(), songBytes);
    });

    test('YoutubeEjsSolver exports var jsc onto globalThis across IIFE boundary (legacy disk cache too)', () async {
      final dir = await Directory.systemTemp.createTemp('kuro_ejs_iife_test');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      const playerUrl = 'https://www.youtube.com/s/player/b6fad11a/base.js';
      // Simulate real yt.solver.lib.min.js + yt.solver.core.min.js where `var lib`
      // and `var jsc` are function-scoped inside an IIFE unless attached to globalThis.
      final libHash = modules['lib']!['hash']!;
      final coreHash = modules['core']!['hash']!;
      final cacheId = sha1
          .convert(utf8.encode('${libHash}_$coreHash'))
          .toString()
          .substring(0, 12);
      const legacyVarModules =
          'var lib = { meriyah: {}, astring: {} };\n'
          'Object.assign(globalThis, lib);\n'
          'var jsc = function(input) { return input; };\n';
      await File('${dir.path}/kuro_ejs_mod_$cacheId.js')
          .writeAsString(legacyVarModules);
      await File('${dir.path}/kuro_ejs_mod_$cacheId.sha256').writeAsString(
        sha256.convert(utf8.encode(legacyVarModules)).toString(),
      );

      var globalJscExported = false;
      var globalModulesReady = false;
      final globalPlayers = <String>{};

      final solver = YoutubeEjsSolver(
        cacheDirectory: () async => dir,
        evalJs: (script) async {
          // Setup IIFE: `var jsc` only survives to subsequent calls if script
          // explicitly assigns `globalThis.jsc = jsc`.
          if (script.contains('var jsc = function')) {
            if (script.contains('globalThis.jsc = jsc')) {
              globalJscExported = true;
              globalModulesReady = true;
            } else {
              // Reproduces the exact bug: __kuroModulesReady became true inside
              // the IIFE while globalThis.jsc remained undefined outside!
              globalModulesReady = true;
              globalJscExported = false;
            }
            return jsonEncode({'ok': globalModulesReady});
          }
          if (!globalModulesReady || !globalJscExported) {
            return jsonEncode({'needModules': true});
          }
          if (script.contains("type: 'preprocessed'")) {
            if (!globalPlayers.contains(playerUrl)) {
              return jsonEncode({'needPlayer': true});
            }
          } else if (script.contains("type: 'player'")) {
            globalPlayers.add(playerUrl);
          }
          return jsonEncode({
            'ok': true,
            'value': {
              'type': 'result',
              'responses': [
                {
                  'type': 'result',
                  'data': {'raw_n': 'solved_n', 'raw_s': 'solved_s'},
                },
              ],
            },
          });
        },
      );
      solver.primePlayerScript(playerUrl, 'var _yt_player={};\u2028\u2029');

      final solved = await solver.solveBulk(playerUrl, {
        JSChallengeType.n: ['raw_n'],
        JSChallengeType.sig: ['raw_s'],
      });
      expect(globalJscExported, isTrue);
      expect(solved, {'raw_n': 'solved_n', 'raw_s': 'solved_s'});
    });

    test('YoutubeStreamFetcher throws HttpException when progressive stream truncates before Content-Length', () async {
      final uri = Uri.parse(
        'https://rr1---sn-abc.googlevideo.com/videoplayback?itag=18',
      );
      http.Client truncatedFactory() => MockClient.streaming((req, _) async {
        return http.StreamedResponse(
          Stream<List<int>>.fromIterable([List<int>.filled(12000, 1)]),
          200,
          contentLength: 50000,
          request: req,
        );
      });

      await expectLater(
        YoutubeStreamFetcher.fetchBytes(
          uri,
          clientFactory: truncatedFactory,
        ).drain<void>(),
        throwsA(isA<HttpException>()),
      );
    });

    test('WebRemixPlayerClient reuses solver disk-cached base.js and rebuilds music SAPISIDHASH for account auth', () async {
      final dir = await Directory.systemTemp.createTemp('kuro_remix_cache_auth');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      const playerUrl = 'https://www.youtube.com/s/player/cached1/base.js';
      final playerId = sha1
          .convert(utf8.encode(playerUrl))
          .toString()
          .substring(0, 12);
      await File('${dir.path}/kuro_player_$playerId.js')
          .writeAsString('var p={signatureTimestamp:20801};');

      var networkBaseJsDownloads = 0;
      String? seenPlayerAuth;
      final mockHttp = MockClient((request) async {
        if (request.url.toString() == playerUrl) {
          networkBaseJsDownloads++;
          return http.Response('unexpected download', 500, request: request);
        }
        if (request.url.host == 'music.youtube.com' && request.url.path == '/') {
          return http.Response(
            '<html>"jsUrl":"\\/s\\/player\\/cached1\\/base.js","visitorData":"vd1"</html>',
            200,
            request: request,
          );
        }
        if (request.url.path == '/youtubei/v1/player') {
          seenPlayerAuth = request.headers['Authorization'];
          return http.Response(
            jsonEncode({
              'playabilityStatus': {'status': 'OK'},
              'streamingData': {
                'formats': [
                  {
                    'itag': 18,
                    'url': 'https://rr1---sn-abc.googlevideo.com/videoplayback?itag=18&n=n0',
                    'mimeType': 'video/mp4',
                    'bitrate': 500000,
                  },
                ],
              },
            }),
            200,
            request: request,
          );
        }
        return http.Response('not found', 404, request: request);
      });

      final solver = YoutubeEjsSolver(
        cacheDirectory: () async => dir,
        httpClient: mockHttp,
        evalJs: (script) async {
          if (script.contains('"ready"')) {
            return jsonEncode({'ok': true, 'value': 'ready'});
          }
          if (script.contains('__kuroModulesReady =')) {
            return jsonEncode({'ok': true});
          }
          return jsonEncode({
            'ok': true,
            'value': {
              'type': 'result',
              'responses': [
                {
                  'type': 'result',
                  'data': {'n0': 'n_ok'},
                },
              ],
            },
          });
        },
      );

      final remix = WebRemixPlayerClient(httpClient: mockHttp, solver: solver);
      final res = await remix.resolve(
        'm02-RHN_hQE',
        authHeaders: const {
          'Cookie': 'SAPISID=test_sapisid_val; SID=123',
          'Authorization': 'SAPISIDHASH 1_wrong_origin',
          'X-Origin': 'https://www.youtube.com',
        },
      );

      expect(networkBaseJsDownloads, 0, reason: 'reused disk-cached base.js');
      expect(res.muxed, hasLength(1));
      expect(res.muxed.first.url.queryParameters['n'], 'n_ok');
      expect(seenPlayerAuth, startsWith('SAPISIDHASH '));
      expect(seenPlayerAuth, isNot('SAPISIDHASH 1_wrong_origin'));
    });

    test('YoutubeEjsSolver circuit breaker resets native runtime on error and skips during cooldown', () async {
      var now = DateTime(2026, 12, 14, 8, 0, 0);
      var evalCalls = 0;
      var resetCalls = 0;
      var shouldFail = true;

      final solver = YoutubeEjsSolver(
        clock: () => now,
        cooldownDuration: const Duration(minutes: 2),
        capabilities: () async => {'engine': 'sandbox', 'largeScriptSupported': true},
        resetJs: () async {
          resetCalls++;
        },
        evalJs: (script) async {
          evalCalls++;
          if (shouldFail) {
            throw PlatformException(code: 'JS_TIMEOUT', message: 'hung');
          }
          if (script.contains('"ready"')) {
            return jsonEncode({'ok': true, 'value': 'ready'});
          }
          return jsonEncode({'ok': true});
        },
      );

      expect(await solver.isAvailable(), isFalse);
      expect(evalCalls, 1);
      expect(resetCalls, 1);
      expect(solver.isCoolingDown, isTrue);
      expect(solver.engine, 'sandbox');
      expect(solver.lastError, contains('JS_TIMEOUT'));

      // Subsequent checks during cooldown skip instantly without hitting evalJs.
      expect(await solver.isAvailable(), isFalse);
      expect(await solver.solveBulk('https://www.youtube.com/s/player/p1/base.js', {
        JSChallengeType.n: ['x'],
      }), isEmpty);
      expect(evalCalls, 1);

      // Once cooldown expires and engine recovers, probe succeeds.
      shouldFail = false;
      now = now.add(const Duration(minutes: 2, seconds: 1));
      expect(solver.isCoolingDown, isFalse);
      expect(await solver.isAvailable(), isTrue);
      expect(evalCalls, 2);
    });

    test('YoutubeEjsSolver persists preprocessed player to disk and prioritizes playback over background', () async {
      final dir = await Directory.systemTemp.createTemp('kuro_preproc_test');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      const playerUrl = 'https://www.youtube.com/s/player/preproc1/base.js';
      final libHash = modules['lib']!['hash']!;
      final coreHash = modules['core']!['hash']!;
      final cacheId = sha1.convert(utf8.encode('${libHash}_$coreHash')).toString().substring(0, 12);
      const fakeModules = 'globalThis.jsc = () => {};';
      await File('${dir.path}/kuro_ejs_mod_$cacheId.js').writeAsString(fakeModules);
      await File('${dir.path}/kuro_ejs_mod_$cacheId.sha256')
          .writeAsString(sha256.convert(utf8.encode(fakeModules)).toString());

      var baseJsFetches = 0;
      final mockHttp = MockClient((req) async {
        if (req.url.toString() == playerUrl) {
          baseJsFetches++;
          return http.Response('var _yt_player={};', 200, request: req);
        }
        return http.Response('not found', 404, request: req);
      });

      // Cold solver run preprocesses base.js and saves preprocessed_player to disk.
      var coldModReady = false;
      final coldPlayers = <String>{};
      final solver1 = YoutubeEjsSolver(
        cacheDirectory: () async => dir,
        httpClient: mockHttp,
        evalJs: (script) async {
          if (script.contains('__kuroModulesReady =')) {
            coldModReady = true;
            return jsonEncode({'ok': true});
          }
          if (!coldModReady) return jsonEncode({'needModules': true});
          if (script.contains("type: 'player'")) {
            coldPlayers.add(playerUrl);
            return jsonEncode({
              'ok': true,
              'preprocessed': 'PREPROC_JS_PAYLOAD_V1',
              'value': {
                'type': 'result',
                'responses': [
                  {'type': 'result', 'data': {'n1': 'd1'}},
                ],
              },
            });
          }
          if (!coldPlayers.contains(playerUrl)) {
            return jsonEncode({'needPlayer': true});
          }
          return jsonEncode({'ok': true});
        },
      );

      final res1 = await solver1.solveBulk(playerUrl, {
        JSChallengeType.n: ['n1'],
      });
      expect(res1, {'n1': 'd1'});
      expect(baseJsFetches, 1);
      // Wait for unawaited disk persistence of preprocessed player payload under heavy parallel I/O.
      for (var i = 0; i < 40; i++) {
        if (await dir.list().any((e) => e is File)) break;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }

      // Fresh cold solver instance reuses disk-persisted preprocessed player without downloading base.js.
      var warmModReady = false;
      var sawPreprocPayload = false;
      final order = <String>[];
      final bg1Started = Completer<void>();
      final bgGate = Completer<void>();

      final solver2 = YoutubeEjsSolver(
        cacheDirectory: () async => dir,
        httpClient: mockHttp,
        evalJs: (script) async {
          if (script.contains('__kuroModulesReady =')) {
            warmModReady = true;
            return jsonEncode({'ok': true});
          }
          if (!warmModReady) return jsonEncode({'needModules': true});
          if (script.contains('PREPROC_JS_PAYLOAD_V1')) {
            sawPreprocPayload = true;
          }
          if (!sawPreprocPayload) {
            return jsonEncode({'needPlayer': true});
          }
          if (script.contains('"n_bg1"')) {
            order.add('bg1_start');
            if (!bg1Started.isCompleted) bg1Started.complete();
            await bgGate.future;
            order.add('bg1_end');
            return jsonEncode({
              'ok': true,
              'value': {
                'type': 'result',
                'responses': [
                  {'type': 'result', 'data': {'n_bg1': 'd_bg1'}},
                ],
              },
            });
          }
          if (script.contains('"n_play"')) {
            order.add('playback');
            return jsonEncode({
              'ok': true,
              'value': {
                'type': 'result',
                'responses': [
                  {'type': 'result', 'data': {'n_play': 'd_play'}},
                ],
              },
            });
          }
          if (script.contains('"n_bg2"')) {
            order.add('bg2');
            return jsonEncode({
              'ok': true,
              'value': {
                'type': 'result',
                'responses': [
                  {'type': 'result', 'data': {'n_bg2': 'd_bg2'}},
                ],
              },
            });
          }
          if (script.contains("type: 'preprocessed'") && !sawPreprocPayload) {
            return jsonEncode({'needPlayer': true});
          }
          return jsonEncode({'ok': false, 'error': 'unexpected base.js fallback'});
        },
      );

      final bg1 = solver2.solveBulk(
        playerUrl,
        {JSChallengeType.n: ['n_bg1']},
        priority: SolverPriority.background,
      );
      await bg1Started.future.timeout(const Duration(seconds: 5));
      final bg2 = solver2.solveBulk(
        playerUrl,
        {JSChallengeType.n: ['n_bg2']},
        priority: SolverPriority.background,
      );
      final playback = solver2.solveBulk(
        playerUrl,
        {JSChallengeType.n: ['n_play']},
        priority: SolverPriority.playback,
      );
      bgGate.complete();

      expect(await bg1, {'n_bg1': 'd_bg1'});
      expect(await playback, {'n_play': 'd_play'});
      expect(await bg2, {'n_bg2': 'd_bg2'});
      expect(sawPreprocPayload, isTrue);
      expect(baseJsFetches, 1, reason: 'did not re-download base.js');
      expect(order, ['bg1_start', 'bg1_end', 'playback', 'bg2']);
    });

    test('MusicService tags candidates by client and StorageService skips capped c=ANDROID URLs', () async {
      final home = await Directory.systemTemp.createTemp('kuro_capped_skip_test');
      addTearDown(() async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              null,
            );
        if (await home.exists()) await home.delete(recursive: true);
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => home.path,
          );

      final music = MusicService.testable();
      music.directResolveForTesting = (id) async => [
        'https://rr1---sn-abc.googlevideo.com/videoplayback?c=ANDROID&itag=140&clen=4000000',
        'https://rr1---sn-abc.googlevideo.com/videoplayback?c=WEB_REMIX&itag=18',
      ];
      final tagged = await music.resolveStreamCandidates('capTest1');
      expect(tagged, hasLength(2));
      expect(tagged.first.isFullLength, isTrue);
      expect(tagged.first.url, contains('itag=18'));
      expect(tagged[1].isFullLength, isFalse);
      expect(tagged[1].isCapped, isTrue);
      expect(
        music.peekCachedStreamUrl('capTest1', fullLengthOnly: true),
        contains('itag=18'),
      );

      // Only capped URL cached -> peekCachedStreamUrl(fullLengthOnly: true) returns null.
      music.directResolveForTesting = (id) async => [
        'https://rr1---sn-abc.googlevideo.com/videoplayback?c=ANDROID&itag=140&clen=4000000',
      ];
      final cappedOnly = await music.resolveStreamCandidates('capTest2');
      expect(cappedOnly.single.isCapped, isTrue);
      expect(music.peekCachedStreamUrl('capTest2', fullLengthOnly: true), isNull);

      // autoCacheTrack never touches the capped c=ANDROID URL when WEB_REMIX returns empty.
      final requestedUrls = <Uri>[];
      final storage = StorageService()..resetForTesting();
      storage.httpClientFactoryForTesting = () => MockClient((req) async {
        requestedUrls.add(req.url);
        return http.Response('unexpected', 500, request: req);
      });
      storage.webRemixClientForTesting = WebRemixPlayerClient(
        httpClient: MockClient((req) async => http.Response('err', 500, request: req)),
        solver: YoutubeEjsSolver(evalJs: (_) async => jsonEncode({'ok': false})),
      );
      await storage.autoCacheTrack(
        'capTest2',
        preferredStreamUrl: cappedOnly.single.url,
      );
      expect(
        requestedUrls.where((u) => u.host.endsWith('googlevideo.com')),
        isEmpty,
      );
    });
  });
}
