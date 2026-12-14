import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'music_link.dart';

/// What the phone handed the app: a link KURO can open, or text it cannot
/// ([link] is null), so the listener can be told.
typedef IncomingLinkHandler = void Function(MusicLink? link);

/// Links the phone hands the app: a tapped YouTube Music link, or text shared
/// to KURO from another app.
///
/// The Android side keeps a link until the app takes it, and this side keeps
/// it until a screen can open it (the app may still be on its splash or
/// introduction), so a link that started the app is not lost.
class IncomingLinks {
  IncomingLinks({MethodChannel? channel, DateTime Function()? clock})
    : _channel = channel ?? const MethodChannel('com.music.kuro/links'),
      _clock = clock ?? DateTime.now;

  static final IncomingLinks instance = IncomingLinks();

  final MethodChannel _channel;
  final DateTime Function() _clock;

  IncomingLinkHandler? _handler;
  ({MusicLink? link})? _pending;
  String? _lastText;
  DateTime? _lastAt;

  /// The same text again within this time is one tap, not two.
  static const _repeat = Duration(seconds: 2);

  /// Starts taking links the phone sends. Call once, at start.
  void listen() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'open') throw MissingPluginException(call.method);
      receive(call.arguments as String?);
      return true;
    });
  }

  /// [handler] opens links from now on. A link that arrived earlier is handed
  /// over at once, then the phone is asked for the one that started the app.
  Future<void> attach(IncomingLinkHandler handler) async {
    _handler = handler;
    final pending = _pending;
    _pending = null;
    if (pending != null) handler(pending.link);
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      receive(await _channel.invokeMethod<String>('initial'));
    } catch (_) {
      // No Android side (tests, an older build): nothing started the app.
    }
  }

  /// Stops [handler] getting links; later ones wait for the next one.
  void detach(IncomingLinkHandler handler) {
    if (_handler == handler) _handler = null;
  }

  /// Takes [text] from the phone: opens the link in it, or keeps it until a
  /// screen is attached.
  @visibleForTesting
  void receive(String? text) {
    if (text == null || text.trim().isEmpty) return;
    final now = _clock();
    if (text == _lastText &&
        _lastAt != null &&
        now.difference(_lastAt!) < _repeat) {
      return;
    }
    _lastText = text;
    _lastAt = now;
    final link = MusicLink.find(text);
    final handler = _handler;
    if (handler == null) {
      _pending = (link: link);
    } else {
      handler(link);
    }
  }

  @visibleForTesting
  void reset() {
    _handler = null;
    _pending = null;
    _lastText = null;
    _lastAt = null;
  }
}
