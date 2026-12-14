import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../providers/player_provider.dart';

/// What the home-screen widget shows: the playing song and whether it plays.
@immutable
class HomeWidgetState {
  const HomeWidgetState({
    this.title = '',
    this.artist = '',
    this.playing = false,
  });

  /// Nothing loaded: the widget shows its resting text.
  static const idle = HomeWidgetState();

  final String title;
  final String artist;
  final bool playing;

  bool get hasSong => title.isNotEmpty;

  Map<String, Object?> toMap() => {
    'title': title,
    'artist': artist,
    'playing': playing,
  };

  @override
  bool operator ==(Object other) =>
      other is HomeWidgetState &&
      other.title == title &&
      other.artist == artist &&
      other.playing == playing;

  @override
  int get hashCode => Object.hash(title, artist, playing);
}

/// Tells the phone's home-screen widget what is playing. The widget itself is
/// native (Android); this only sends it the song and the play state when they
/// change. Its buttons talk to the media session directly, so they work with
/// the app closed.
class HomeWidgetSync {
  HomeWidgetSync({
    Future<void> Function(Map<String, Object?> state)? send,
    this.settle = const Duration(milliseconds: 300),
  }) : _send = send ?? _channelSend;

  static const MethodChannel channel = MethodChannel('com.music.kuro/widget');

  final Future<void> Function(Map<String, Object?> state) _send;

  /// A short wait so a burst of changes (a song loading) sends once.
  final Duration settle;

  PlayerProvider? _player;
  Timer? _timer;
  HomeWidgetState? _sent;

  static Future<void> _channelSend(Map<String, Object?> state) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await channel.invokeMethod<void>('update', state);
    } catch (_) {
      // No widget host (tests, an older build): nothing to tell.
    }
  }

  /// The state the widget should show for [player].
  static HomeWidgetState stateOf(PlayerProvider player) {
    final song = player.currentSong;
    if (song == null) return HomeWidgetState.idle;
    return HomeWidgetState(
      title: song.title,
      artist: song.artist,
      playing: player.isPlaying,
    );
  }

  void attach(PlayerProvider player) {
    _player?.removeListener(_changed);
    _player = player..addListener(_changed);
    _changed();
  }

  void _changed() {
    final player = _player;
    if (player == null) return;
    final now = stateOf(player);
    if (now == _sent) return;
    _timer?.cancel();
    _timer = Timer(settle, () => unawaited(_push(player)));
  }

  Future<void> _push(PlayerProvider player) async {
    final now = stateOf(player);
    if (now == _sent) return;
    _sent = now;
    await _send(now.toMap());
  }

  void dispose() {
    _timer?.cancel();
    _player?.removeListener(_changed);
    _player = null;
  }
}
