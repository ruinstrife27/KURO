// The cookie reader must work with the phone's older native code (which only
// knew a single `url`) as well as the newer (which takes `urls`), and must say
// why when it cannot read, instead of looking like "signed out".
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/services/yt_account.dart';
import 'package:kuro_music/ui/account/yt_sign_in_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.music.kuro/account');

  void native(Future<Object?> Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, handler);
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
  }

  const jar = {
    'https://music.youtube.com': 'SAPISID=a; SID=b',
    'https://www.youtube.com': 'SID=b; YSC=c',
    'https://accounts.google.com': 'LSID=g',
  };

  setUp(() => NativeAccountCookies.lastProblem = null);

  test('works with native code that only knows one url', () async {
    native((call) async {
      final url = call.arguments['url'] as String?;
      if (url == null) {
        throw PlatformException(code: 'bad', message: 'null url');
      }
      return jar[url];
    });
    final header = await const NativeAccountCookies().read();
    expect(YtAuth.names(header), ['SAPISID', 'SID', 'YSC']);
    expect(NativeAccountCookies.lastProblem, isNull);
  });

  test('works with native code that takes a list', () async {
    native((call) async {
      final urls = (call.arguments['urls'] as List?)?.cast<String>();
      if (urls == null) throw PlatformException(code: 'bad');
      return urls.map((u) => jar[u]).whereType<String>().join('; ');
    });
    final header = await const NativeAccountCookies().read();
    expect(YtAuth.names(header), containsAll(['SAPISID', 'SID', 'YSC']));
    expect(await const NativeAccountCookies().readGoogle(), 'LSID=g');
  });

  test('says why when the web view cannot be read', () async {
    native(
      (call) async =>
          throw PlatformException(code: 'boom', message: 'no web view'),
    );
    expect(await const NativeAccountCookies().read(), isNull);
    expect(NativeAccountCookies.lastProblem, contains('boom'));
  });

  test('says to rebuild when the app has no cookie reader at all', () async {
    // No handler registered: the channel answers "missing plugin".
    expect(await const NativeAccountCookies().read(), isNull);
    expect(NativeAccountCookies.lastProblem, contains('rebuild'));
  });

  test('the sign-in page explains an unreadable session in words', () {
    expect(
      YtSignInScreen.explain(
        pageSaysSignedIn: true,
        googleSession: false,
        problem: 'the cookie reader failed: boom',
      ),
      allOf(contains('signed in on the page'), contains('boom')),
    );
  });
}
