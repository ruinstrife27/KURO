import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What the listener allows KURO to do with their YouTube account. Each one
/// is a switch they can turn off, and only the last changes anything in the
/// account.
class AccountOptions extends ChangeNotifier {
  AccountOptions() {
    unawaited(_load());
  }

  static const _ageKey = 'kuro_acct_age_with_account';
  static const _fallbackKey = 'kuro_acct_stream_fallback';
  static const _historyKey = 'kuro_acct_use_history';
  static const _likesKey = 'kuro_acct_send_likes';

  bool _ageWithAccount = true;
  bool _streamFallbackWithAccount = true;
  bool _useHistory = true;
  bool _sendLikes = false;
  bool _disposed = false;

  /// Age-restricted songs are asked for as the signed-in listener, so the song
  /// itself plays. Reads only.
  bool get ageWithAccount => _ageWithAccount;

  /// When direct stream lookup is rate-limited or blocked, try once as the
  /// signed-in listener. Reads only.
  bool get streamFallbackWithAccount => _streamFallbackWithAccount;

  /// What was played on YouTube Music also shapes the picks. Reads only.
  bool get useHistory => _useHistory;

  /// A song liked or un-liked in KURO is liked or un-liked on YouTube too. Off
  /// until the listener turns it on: it is the only option that changes the
  /// account.
  bool get sendLikes => _sendLikes;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _ageWithAccount = prefs.getBool(_ageKey) ?? true;
      _streamFallbackWithAccount = prefs.getBool(_fallbackKey) ?? true;
      _useHistory = prefs.getBool(_historyKey) ?? true;
      _sendLikes = prefs.getBool(_likesKey) ?? false;
      notifyListeners();
    } catch (_) {
      // No storage here: the defaults stay.
    }
  }

  Future<void> setAgeWithAccount(bool on) =>
      _set(_ageKey, on, () => _ageWithAccount = on);

  Future<void> setStreamFallbackWithAccount(bool on) =>
      _set(_fallbackKey, on, () => _streamFallbackWithAccount = on);

  Future<void> setUseHistory(bool on) =>
      _set(_historyKey, on, () => _useHistory = on);

  Future<void> setSendLikes(bool on) =>
      _set(_likesKey, on, () => _sendLikes = on);

  Future<void> _set(String key, bool on, void Function() apply) async {
    apply();
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, on);
    } catch (_) {}
  }
}
