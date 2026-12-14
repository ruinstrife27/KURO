import 'dart:async';

import '../models/song_model.dart';
import '../providers/account_options_provider.dart';
import '../providers/library_provider.dart';
import 'debug_log_service.dart';
import 'music_service.dart';
import 'yt_account.dart';
import 'yt_music_next_client.dart';

/// Joins the listener's YouTube account to the parts of KURO that may use it:
/// playing an age-restricted song as the account, and passing a like on to
/// YouTube. It does only what the switches in [AccountOptions] allow, and does
/// nothing while signed out.
class AccountBridge {
  AccountBridge({
    YtMusicNextClient? client,
    MusicService? music,
    this.retryAfter = const Duration(seconds: 2),
  }) : _client = client,
       _music = music;

  final YtMusicNextClient? _client;
  final MusicService? _music;

  /// Wait before the one retry of a like that did not go through.
  final Duration retryAfter;

  YtAccountProvider? _account;
  AccountOptions? _options;

  /// Likes passed on to YouTube since the app started, for the debug screen.
  int sent = 0;

  /// Why the last like did not go through, or null.
  String? lastError;

  YtMusicNextClient get _youtube => _client ?? YtMusicNextClient.shared;

  /// The site the player's sign-in headers are made for.
  static const playerOrigin = 'https://www.youtube.com';

  /// Called whenever the account, the switches or the library change.
  void bind(
    YtAccountProvider account,
    AccountOptions options,
    LibraryProvider library,
  ) {
    _account = account;
    _options = options;
    final music = _music ?? MusicService();
    music.accountHeaders = playerHeaders;
    music.fallbackAccountHeaders = fallbackPlayerHeaders;
    library.onFavoriteChanged = (song, liked) =>
        unawaited(sendLike(song, liked));
  }

  /// The headers an age-restricted song is asked for with, or null.
  Future<Map<String, String>?> playerHeaders() async {
    final account = _account;
    final options = _options;
    if (account == null || options == null) return null;
    if (!account.signedIn || !options.ageWithAccount) return null;
    return account.authHeaders(origin: playerOrigin);
  }

  /// The headers a rate-limited or blocked stream lookup is retried with, or
  /// null when signed out or switched off.
  Future<Map<String, String>?> fallbackPlayerHeaders() async {
    final account = _account;
    final options = _options;
    if (account == null || options == null) return null;
    if (!account.signedIn || !options.streamFallbackWithAccount) return null;
    return account.authHeaders(origin: playerOrigin);
  }

  /// Likes or un-likes [song] on YouTube, if the listener turned that on and is
  /// signed in. A failure is logged, tried once more, and never reaches the
  /// listener as an error: the like is kept in KURO either way.
  Future<void> sendLike(SongModel song, bool liked) async {
    final account = _account;
    final options = _options;
    if (account == null || options == null) return;
    if (!options.sendLikes || !account.signedIn) return;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final headers = await account.authHeaders();
        if (headers == null) return;
        await _youtube.rate(song.id, like: liked, auth: headers);
        sent++;
        lastError = null;
        return;
      } catch (e) {
        lastError = e.toString().split('\n').first;
        DebugLogService().network(
          'AccountBridge',
          'Could not ${liked ? 'like' : 'un-like'} ${song.id} on YouTube: $e',
        );
        if (attempt == 0) await Future<void>.delayed(retryAfter);
      }
    }
  }
}
