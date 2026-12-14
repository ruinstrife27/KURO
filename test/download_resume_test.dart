// A song's own stream that loses its connection part-way is kept, and the next
// try asks only for the rest; a refusal, a cancel or a wrong size keeps
// nothing.

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/services/download_failure.dart';
import 'package:kuro_music/services/storage_service.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const total = 40000;
  // Each byte says where it is, so a resumed file that repeats or skips a
  // piece does not match.
  final song = List<int>.generate(total, (i) => i % 251);

  late Directory dir;
  late StorageService storage;
  late List<DownloadFailure> notes;
  late List<int> asked;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('kuro_resume_test');
    storage = StorageService();
    notes = [];
    asked = [];
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  /// The song from [start], in 4000-byte pieces; with [cutAt] the connection
  /// drops once that many bytes of the whole song were sent.
  Stream<List<int>> serve(int start, {int? cutAt, Object? error}) async* {
    asked.add(start);
    for (var at = start; at < total; at += 4000) {
      if (cutAt != null && at >= cutAt) {
        throw error ?? const SocketException('Connection reset by peer');
      }
      final end = at + 4000 > total ? total : at + 4000;
      yield song.sublist(at, end);
    }
  }

  Future<({ResumableOutcome outcome, File? file})> save(
    Stream<List<int>> Function(int start) open, {
    bool canResume = true,
    bool Function()? cancelled,
  }) => storage.saveStreamResumably(
    dir: dir,
    songId: 'abc',
    tag: '140',
    totalBytes: total,
    canResume: canResume,
    open: open,
    cancelled: cancelled ?? () => false,
    note: notes.add,
  );

  test('a whole stream is saved in one go', () async {
    final r = await save((s) => serve(s));
    expect(r.outcome, ResumableOutcome.saved);
    expect(await r.file!.readAsBytes(), song);
    expect(asked, [0]);
  });

  test(
    'a dropped connection keeps the bytes, and the next try carries on',
    () async {
      final first = await save((s) => serve(s, cutAt: 16000));
      expect(first.outcome, ResumableOutcome.kept);
      expect(await first.file!.length(), 16000);
      expect(notes, [DownloadFailure.timedOut]);

      final second = await save((s) => serve(s));
      expect(second.outcome, ResumableOutcome.saved);
      expect(asked, [0, 16000]);
      expect(await second.file!.readAsBytes(), song);
    },
  );

  test('a stream that goes quiet is kept too', () async {
    final first = await save(
      (s) => serve(s, cutAt: 8000, error: TimeoutException('quiet')),
    );
    expect(first.outcome, ResumableOutcome.kept);
    final second = await save((s) => serve(s));
    expect(second.outcome, ResumableOutcome.saved);
    expect(await second.file!.readAsBytes(), song);
  });

  test('a refusal with nothing new keeps nothing', () async {
    // Half the song from an earlier try...
    await save((s) => serve(s, cutAt: 20000));
    // ...then the carry-on is refused before a byte arrives.
    final r = await save(
      (s) => serve(s, cutAt: s, error: FatalFailureException('refused', 403)),
    );
    expect(r.outcome, ResumableOutcome.failed);
    expect(notes.last, DownloadFailure.blocked);
    expect(dir.listSync(), isEmpty);
  });

  test('a cancel keeps nothing', () async {
    var stop = false;
    final r = await save((s) async* {
      await for (final piece in serve(s)) {
        stop = true;
        yield piece;
      }
    }, cancelled: () => stop);
    expect(r.outcome, ResumableOutcome.failed);
    expect(dir.listSync(), isEmpty);
    expect(notes, isEmpty);
  });

  test('a stream that gives more than it promised is thrown away', () async {
    final r = await save((s) async* {
      yield* serve(s);
      yield [1, 2, 3];
    });
    expect(r.outcome, ResumableOutcome.failed);
    expect(dir.listSync(), isEmpty);
  });

  test('without a way to carry on, every try starts from the top', () async {
    final first = await save((s) => serve(s, cutAt: 16000), canResume: false);
    expect(first.outcome, ResumableOutcome.failed);
    expect(dir.listSync(), isEmpty);
    await save((s) => serve(s), canResume: false);
    expect(asked, [0, 0]);
  });

  test('a file already whole from an earlier try is used as it is', () async {
    await File('${dir.path}/abc.m4a.140.$total.part').writeAsBytes(song);
    final r = await save((s) => serve(s));
    expect(r.outcome, ResumableOutcome.saved);
    expect(asked, isEmpty);
  });

  test(
    'a kept file is named so the cache clean-up counts it as live',
    () async {
      final r = await save((s) => serve(s, cutAt: 16000));
      final name = r.file!.uri.pathSegments.last;
      expect(name.endsWith('.part'), isTrue);
      expect(name.split('.').first, 'abc');
    },
  );
}
