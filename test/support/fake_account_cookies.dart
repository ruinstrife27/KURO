// A stand-in for the web view's cookie jar, so tests can "sign in" and out.
import 'package:kuro_music/services/yt_account.dart';

class FakeAccountCookies implements AccountCookies {
  FakeAccountCookies({this.value, this.google});

  /// The cookie header the "web view" holds, or null when signed out.
  String? value;

  /// The cookie header of the Google sign-in pages, or null.
  String? google;

  /// What the sign-in page leaves behind when it works.
  static const signedIn = 'SAPISID=abc; SID=xyz';

  @override
  Future<String?> read() async => value;

  @override
  Future<String?> readGoogle() async => google;

  @override
  Future<void> clear() async => value = null;
}
