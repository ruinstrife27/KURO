// SkipMemory: counting, expiry, size limit and tolerant reading.
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/services/skip_memory.dart';

void main() {
  final now = DateTime(2026, 6, 1, 12);

  test('counts skips per artist', () {
    final memory = SkipMemory.empty.record('aria', now).record('aria', now).record('bo', now);

    expect(memory.activeCounts(now), {'aria': 2, 'bo': 1});
  });

  test('recording returns a new memory and leaves the old one alone', () {
    const before = SkipMemory.empty;
    before.record('aria', now);

    expect(before.activeCounts(now), isEmpty);
  });

  test('skips older than the expiry no longer count', () {
    final memory = SkipMemory.empty.record('aria', now);

    expect(memory.activeCounts(now.add(SkipMemory.expiry - const Duration(minutes: 1))), {'aria': 1});
    expect(memory.activeCounts(now.add(SkipMemory.expiry + const Duration(minutes: 1))), isEmpty);
  });

  test('a skip after the old ones expired starts from one again', () {
    final old = SkipMemory.empty.record('aria', now).record('aria', now);
    final later = now.add(SkipMemory.expiry + const Duration(days: 1));

    expect(old.record('aria', later).activeCounts(later), {'aria': 1});
  });

  test('an empty artist key is ignored', () {
    expect(SkipMemory.empty.record('', now).activeCounts(now), isEmpty);
  });

  test('keeps at most the limit, dropping the least recent artists', () {
    var memory = SkipMemory.empty;
    for (var i = 0; i < SkipMemory.maxArtists + 10; i++) {
      memory = memory.record('artist$i', now.add(Duration(minutes: i)));
    }
    final counts = memory.activeCounts(now.add(const Duration(days: 1)));

    expect(counts.length, SkipMemory.maxArtists);
    expect(counts.containsKey('artist0'), isFalse);
    expect(counts.containsKey('artist${SkipMemory.maxArtists + 9}'), isTrue);
  });

  test('survives a round trip through JSON', () {
    final memory = SkipMemory.empty.record('aria', now).record('aria', now).record('bo', now);

    final copy = SkipMemory.fromJson(memory.toJson());

    expect(copy.activeCounts(now), {'aria': 2, 'bo': 1});
  });

  test('unreadable data gives an empty memory instead of an error', () {
    expect(SkipMemory.fromJson(null).activeCounts(now), isEmpty);
    expect(SkipMemory.fromJson('').activeCounts(now), isEmpty);
    expect(SkipMemory.fromJson('not json').activeCounts(now), isEmpty);
    expect(SkipMemory.fromJson('[1,2,3]').activeCounts(now), isEmpty);
  });

  test('a damaged entry is skipped and the rest are kept', () {
    final good = now.millisecondsSinceEpoch;
    final memory = SkipMemory.fromJson('{"aria":[2,$good],"bad":"x","worse":[0,$good],"also":[1]}');

    expect(memory.activeCounts(now), {'aria': 2});
  });
}
