// Working out the moves that bring a YouTube playlist into the listener's
// order.

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/services/playlist_order.dart';
import 'package:kuro_music/services/yt_music_next_client.dart';

List<PlaylistItem> _held(List<String> ids) => [
  for (final id in ids) PlaylistItem(videoId: id, setVideoId: 'set-$id'),
];

void main() {
  test('nothing moves when the order is already right', () {
    expect(
      PlaylistOrder.moves(_held(['a', 'b', 'c']), ['a', 'b', 'c']),
      isEmpty,
    );
    expect(PlaylistOrder.moves(_held(['a']), ['a']), isEmpty);
    expect(PlaylistOrder.moves(_held([]), []), isEmpty);
  });

  test('one song taken to the top is one move', () {
    final moves = PlaylistOrder.moves(_held(['a', 'b', 'c', 'd']), [
      'd',
      'a',
      'b',
      'c',
    ]);
    expect(moves, const [
      PlaylistMove(setVideoId: 'set-d', beforeSetVideoId: 'set-a'),
    ]);
  });

  test('one song taken to the end moves the others ahead of it', () {
    // A song can only be put before another, so the last one stays put.
    final held = _held(['a', 'b', 'c', 'd']);
    const wanted = ['b', 'c', 'd', 'a'];
    final moves = PlaylistOrder.moves(held, wanted);
    expect(moves, hasLength(3));
    expect(PlaylistOrder.apply(held, moves), wanted);
  });

  test('a reversed list takes one move fewer than its length', () {
    final held = _held(['a', 'b', 'c', 'd', 'e']);
    const wanted = ['e', 'd', 'c', 'b', 'a'];
    final moves = PlaylistOrder.moves(held, wanted);
    expect(moves, hasLength(4));
    expect(PlaylistOrder.apply(held, moves), wanted);
  });

  test('songs only one side has are left where they are', () {
    final held = _held(['a', 'x', 'b', 'c']);
    final moves = PlaylistOrder.moves(held, ['c', 'new', 'a', 'b']);
    expect(PlaylistOrder.apply(held, moves), ['c', 'a', 'x', 'b']);
  });

  test('any shuffle comes out right, with as few moves as can be', () {
    final random = Random(7);
    for (var round = 0; round < 200; round++) {
      final n = 1 + random.nextInt(30);
      final ids = [for (var i = 0; i < n; i++) 's$i'];
      final held = _held(ids);
      final wanted = List.of(ids)..shuffle(random);
      final moves = PlaylistOrder.moves(held, wanted);
      expect(PlaylistOrder.apply(held, moves), wanted, reason: '$wanted');

      // Every song outside the longest run already in order has to move.
      final place = {for (var i = 0; i < n; i++) ids[i]: i};
      final at = [for (final id in wanted) place[id]!];
      final best = List<int>.filled(n, 1);
      for (var i = 0; i < n; i++) {
        for (var j = 0; j < i; j++) {
          if (at[j] < at[i]) best[i] = max(best[i], best[j] + 1);
        }
      }
      expect(moves.length, n - best.last);
      expect(moves.length, greaterThanOrEqualTo(n - best.reduce(max)));
    }
  });

  test('very long playlists are left in the order they have', () {
    final ids = [for (var i = 0; i <= PlaylistOrder.maxSongs; i++) 's$i'];
    expect(PlaylistOrder.moves(_held(ids), ids.reversed.toList()), isEmpty);
  });
}
