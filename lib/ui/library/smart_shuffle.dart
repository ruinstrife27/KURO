import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/playlist_model.dart';
import '../../models/song_model.dart';
import '../../providers/library_provider.dart';
import '../../providers/player_provider.dart';
import '../../services/recommendation_engine_service.dart';
import '../widgets/liquid_glass_toast.dart';

/// Smart shuffle: the playlist in random order with a suggested song after
/// every few of its own, found from the radios of a couple of its songs.
abstract final class SmartShuffle {
  /// One suggestion after this many of the playlist's own songs.
  static const int every = 3;

  /// Radios asked for.
  static const int seedCount = 2;

  /// A couple of the playlist's songs to find suggestions from.
  static List<SongModel> seeds(List<SongModel> songs, math.Random random) {
    final pool = [
      for (final s in songs)
        if (s.id.isNotEmpty) s,
    ]..shuffle(random);
    return pool.take(seedCount).toList();
  }

  /// The playlist shuffled, with [suggestions] woven in, one after every
  /// [every] songs. A suggestion already in the playlist, or twice, is left
  /// out; there are never more suggestions than a third of the queue.
  static List<SongModel> mix(
    List<SongModel> songs,
    List<SongModel> suggestions,
    math.Random random,
  ) {
    final own = List.of(songs)..shuffle(random);
    final taken = {for (final s in songs) s.id};
    final extra = [
      for (final s in suggestions)
        if (s.id.isNotEmpty && taken.add(s.id)) s,
    ];
    final room = own.length ~/ every;
    final mixed = <SongModel>[];
    var used = 0;
    for (var i = 0; i < own.length; i++) {
      mixed.add(own[i]);
      if ((i + 1) % every == 0 && used < room && used < extra.length) {
        mixed.add(extra[used++]);
      }
    }
    // A short playlist still gets one.
    if (used == 0 && extra.isNotEmpty && own.isNotEmpty) mixed.add(extra.first);
    return mixed;
  }

  /// The songs in [mixed] that were not in the playlist.
  static int suggestedIn(List<SongModel> mixed, List<SongModel> songs) {
    final own = {for (final s in songs) s.id};
    return mixed.where((s) => !own.contains(s.id)).length;
  }
}

/// Plays [playlist] with smart shuffle. When no suggestions can be found
/// (offline, or the service does not answer) it plays a plain shuffle and
/// says so.
Future<void> playSmartShuffle(
  BuildContext context,
  PlaylistModel playlist, {
  Future<List<SongModel>> Function(String songId)? radio,
  math.Random? random,
}) async {
  final blocked = context.read<LibraryProvider?>()?.blocklist;
  final songs = [
    for (final s in playlist.songs)
      if (blocked == null || !blocked.isSongBlocked(s)) s,
  ];
  if (songs.isEmpty) {
    if (playlist.songs.isNotEmpty) {
      LiquidGlassToast.show(
        context,
        message: 'Every song in this playlist is blocked',
        icon: Icons.block_rounded,
      );
    }
    return;
  }
  final player = context.read<PlayerProvider>();
  final dice = random ?? math.Random();
  final find = radio ?? RecommendationEngineService().radioFor;
  LiquidGlassToast.show(
    context,
    message: 'Smart shuffle',
    subtitle: 'Finding songs that fit ${playlist.title}',
    icon: Icons.auto_awesome_rounded,
  );
  final found = <SongModel>[];
  for (final seed in SmartShuffle.seeds(songs, dice)) {
    try {
      found.addAll(
        (await find(seed.id)).where(
          (s) =>
              s.id != seed.id &&
              (blocked == null || !blocked.isSongBlocked(s)),
        ),
      );
    } catch (_) {
      // That radio is skipped.
    }
  }
  found.shuffle(dice);
  final mixed = SmartShuffle.mix(songs, found, dice);
  final added = SmartShuffle.suggestedIn(mixed, songs);
  if (!context.mounted) return;
  if (added == 0) {
    LiquidGlassToast.show(
      context,
      message: 'Shuffled without suggestions',
      subtitle: 'None could be found right now',
      icon: Icons.shuffle_rounded,
    );
    await player.playShuffled(songs, label: playlist.title);
    return;
  }
  // The mix is already random, so shuffle stays off and the order holds.
  if (player.isShuffle) player.toggleShuffle();
  await player.playSong(
    mixed.first,
    newQueue: mixed,
    label: '${playlist.title} · Smart shuffle',
  );
}
