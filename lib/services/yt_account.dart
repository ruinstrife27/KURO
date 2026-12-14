import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'debug_log_service.dart';
import 'yt_account_info.dart';

/// Where the signed-in Google cookies for YouTube Music are kept: by the
/// phone's own web view, never copied into KURO's storage.
abstract class AccountCookies {
  /// The cookie header for music.youtube.com (`name=value; name=value`), or
  /// null when there is none.
  Future<String?> read();

  /// The cookie header of the Google sign-in pages, or null when there is
  /// none. A listener can be signed in to Google without YouTube having been
  /// told yet; this is how the sign-in page notices that.
  Future<String?> readGoogle();

  /// Signs out of the web view: every cookie is removed.
  Future<void> clear();
}

/// Reads the web view's cookie jar through the Android side of the app. It is
/// the only way to see cookies the page marks as hidden from scripts.
class NativeAccountCookies implements AccountCookies {
  const NativeAccountCookies();

  static const _channel = MethodChannel('com.music.kuro/account');

  /// Where YouTube Music keeps its session: its own address and YouTube.
  static const youtubeUrls = [YtAuth.origin, 'https://www.youtube.com'];

  /// Where Google keeps its session.
  static const googleUrls = [
    'https://accounts.google.com',
    'https://www.google.com',
  ];

  /// Why the last read of the web view's cookies failed, in words, or null
  /// when it did not. Shown on the debug screen: an unreadable web view looks
  /// exactly like being signed out otherwise.
  static String? lastProblem;

  /// Reads each address on its own and joins the cookies (a name appears once).
  /// Both the single `url` and the `urls` list are sent, so this works with the
  /// phone's older native code (which only knew `url`) as well as the newer.
  Future<String?> _read(List<String> urls) async {
    final byName = <String, String>{};
    String? problem;
    for (final url in urls) {
      try {
        final header = await _channel.invokeMethod<String>('cookies', {
          'url': url,
          'urls': [url],
        });
        if (header == null) continue;
        for (final part in header.split(';')) {
          final pair = part.trim();
          final eq = pair.indexOf('=');
          if (eq > 0) byName.putIfAbsent(pair.substring(0, eq), () => pair);
        }
      } on MissingPluginException {
        problem = 'the app has no cookie reader (rebuild the app fully)';
      } on PlatformException catch (e) {
        problem = 'the cookie reader failed: ${e.code} ${e.message ?? ''}'
            .trim();
      }
    }
    lastProblem = problem;
    if (problem != null) {
      DebugLogService().network('Account', 'Cookie read problem: $problem');
    }
    return byName.isEmpty ? null : byName.values.join('; ');
  }

  @override
  Future<String?> read() => _read(youtubeUrls);

  @override
  Future<String?> readGoogle() => _read(googleUrls);

  @override
  Future<void> clear() async {
    try {
      await _channel.invokeMethod<void>('clear');
    } on MissingPluginException {
      // Nothing to clear on a platform without the web view jar.
    } on PlatformException {
      // The next sign-in check will say whether the cookies are still there.
    }
  }
}

/// What YouTube's own web player sends to say who is asking: the cookies, and
/// a short-lived hash made from one of them.
class YtAuth {
  const YtAuth._();

  static const origin = 'https://music.youtube.com';

  /// The names of the cookies in a cookie header (never their values).
  static List<String> names(String? header) {
    if (header == null) return const [];
    return [
      for (final part in header.split(';'))
        if (part.contains('=')) part.trim().split('=').first,
    ];
  }

  /// The value of cookie [name] in a cookie header, or null.
  static String? cookie(String header, String name) {
    for (final part in header.split(';')) {
      final trimmed = part.trim();
      final eq = trimmed.indexOf('=');
      if (eq <= 0) continue;
      if (trimmed.substring(0, eq) == name) {
        final value = trimmed.substring(eq + 1);
        return value.isEmpty ? null : value;
      }
    }
    return null;
  }

  /// The cookie the hash is made from: `SAPISID`, or one of its secure copies.
  static String? sapisid(String header) =>
      cookie(header, 'SAPISID') ??
      cookie(header, '__Secure-3PAPISID') ??
      cookie(header, '__Secure-1PAPISID');

  /// `SAPISIDHASH <seconds>_<sha1 of "seconds sapisid origin">`.
  static String sapisidHash(
    String sapisid,
    DateTime now, {
    String origin = YtAuth.origin,
  }) {
    final seconds = now.millisecondsSinceEpoch ~/ 1000;
    final digest = sha1.convert(utf8.encode('$seconds $sapisid $origin'));
    return 'SAPISIDHASH ${seconds}_$digest';
  }

  /// The headers that make a request count as the signed-in listener's, or null
  /// when the cookies do not hold a sign-in.
  ///
  /// The hash is made for [origin] and must be sent with a request to that same
  /// site: YouTube Music's own by default, `https://www.youtube.com` for the
  /// player.
  static Map<String, String>? headers(
    String? cookies,
    DateTime now, {
    String origin = YtAuth.origin,
  }) {
    if (cookies == null || cookies.isEmpty) return null;
    final id = sapisid(cookies);
    if (id == null) return null;
    return {
      'Cookie': cookies,
      'Authorization': sapisidHash(id, now, origin: origin),
      'X-Goog-AuthUser': '0',
      'X-Origin': origin,
    };
  }
}

/// Whether the listener has signed in with their Google account, and the means
/// to sign in and out. Signing in is optional: it only lets KURO ask YouTube
/// Music for what it recommends to that account.
class YtAccountProvider extends ChangeNotifier with WidgetsBindingObserver {
  YtAccountProvider({
    AccountCookies? cookies,
    DateTime Function()? clock,
    bool observeLifecycle = true,
    Future<YtAccountInfo?> Function(Map<String, String> headers)? infoLoader,
  }) : _cookies = cookies ?? const NativeAccountCookies(),
       _clock = clock ?? DateTime.now,
       _infoLoader = infoLoader {
    if (observeLifecycle) {
      try {
        WidgetsBinding.instance.addObserver(this);
        _watching = true;
      } catch (_) {
        // No binding yet (a plain unit test): nothing to watch.
      }
    }
  }

  final AccountCookies _cookies;
  final DateTime Function() _clock;

  /// Asks YouTube Music who the headers belong to. Null: nobody is asked (the
  /// account is then just "signed in").
  final Future<YtAccountInfo?> Function(Map<String, String> headers)?
  _infoLoader;

  static const _infoKey = 'kuro_yt_account_info';

  YtAccountInfo? _info;
  bool _loadingInfo = false;
  List<String> _cookieNames = const [];
  bool _googleSession = false;
  bool _signedIn = false;
  bool _checked = false;
  bool _disposed = false;
  bool _watching = false;

  bool get signedIn => _signedIn;

  /// The name, handle and picture of the signed-in account, once known.
  YtAccountInfo? get info => _info;

  /// The names (never the values) of the YouTube cookies the web view holds.
  /// For the debug screen.
  List<String> get cookieNames => _cookieNames;

  /// True when the web view holds a Google session.
  bool get googleSession => _googleSession;

  /// Signed in to Google but YouTube has not been told yet: the sign-in page
  /// then visits the YouTube sign-in address to finish the job.
  bool get needsYoutubeSession => _googleSession && !_signedIn;

  /// False until the first check of the cookies finished.
  bool get checked => _checked;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The web view may have been signed in or out while the app was away.
    if (state == AppLifecycleState.resumed) refresh();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_watching) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Looks at the cookies again and updates [signedIn].
  Future<void> refresh() async {
    final header = await _cookies.read();
    final google = await _cookies.readGoogle();
    final now = header != null && YtAuth.sapisid(header) != null;
    final googleNow =
        google != null &&
        (YtAuth.cookie(google, 'SID') != null ||
            YtAuth.sapisid(google) != null);
    final names = YtAuth.names(header);
    final changed =
        now != _signedIn ||
        !_checked ||
        googleNow != _googleSession ||
        names.length != _cookieNames.length;
    if (changed) {
      DebugLogService().info(
        'Account',
        'YouTube session: ${now ? 'found' : 'none'}; Google session: '
            '${googleNow ? 'found' : 'none'}',
        details:
            'YouTube cookies seen: ${names.isEmpty ? 'none' : names.join(', ')}',
      );
    }
    _cookieNames = names;
    _googleSession = googleNow;
    if (now != _signedIn || !_checked) {
      _signedIn = now;
      _checked = true;
      if (!now) await _forgetInfo();
    } else if (!changed) {
      return;
    }
    if (now && _info == null) await _restoreInfo();
    notifyListeners();
    if (now && _info == null) await loadInfo();
  }

  /// Asks YouTube Music who is signed in and keeps the answer. A failure leaves
  /// the account as "signed in" without a name.
  Future<void> loadInfo() async {
    final loader = _infoLoader;
    if (loader == null || _loadingInfo || !_signedIn) return;
    _loadingInfo = true;
    try {
      final headers = await authHeaders();
      if (headers == null) return;
      final found = await loader(headers);
      if (found != null && _signedIn && found != _info) {
        _info = found;
        await _saveInfo(found);
        notifyListeners();
      }
    } catch (e) {
      DebugLogService().network('Account', 'Could not read the account: $e');
    } finally {
      _loadingInfo = false;
    }
  }

  Future<void> _restoreInfo() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final text = prefs.getString(_infoKey);
      if (text == null) return;
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) {
        _info = YtAccountInfo.fromJson(decoded);
      }
    } catch (_) {
      // Nothing saved, or no storage here: the name is asked for again.
    }
  }

  Future<void> _saveInfo(YtAccountInfo info) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_infoKey, jsonEncode(info.toJson()));
    } catch (_) {}
  }

  Future<void> _forgetInfo() async {
    _info = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_infoKey);
    } catch (_) {}
  }

  /// Headers for a request as the signed-in listener, or null when signed out.
  Future<Map<String, String>?> authHeaders({
    String origin = YtAuth.origin,
  }) async => YtAuth.headers(await _cookies.read(), _clock(), origin: origin);

  Future<void> signOut() async {
    await _cookies.clear();
    _signedIn = false;
    _googleSession = false;
    _cookieNames = const [];
    _checked = true;
    await _forgetInfo();
    notifyListeners();
  }
}
