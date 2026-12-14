// What the app shows once someone is signed in: their name and handle in the
// account panel, and the whole story (cookies, Google session, feed) on the
// debug screen.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuro_music/providers/account_feed_provider.dart';
import 'package:kuro_music/services/yt_account.dart';
import 'package:kuro_music/services/yt_account_info.dart';
import 'package:kuro_music/services/youtube_access.dart';
import 'package:kuro_music/theme/app_theme.dart';
import 'package:kuro_music/ui/account/account_panel.dart';
import 'package:kuro_music/ui/account/account_sheet.dart';
import 'package:kuro_music/ui/debug/debug_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_account_cookies.dart';

Future<YtAccountProvider> _account(
  FakeAccountCookies cookies, {
  YtAccountInfo? info,
}) async {
  final account = YtAccountProvider(
    cookies: cookies,
    observeLifecycle: false,
    infoLoader: info == null ? null : (_) async => info,
  );
  await account.refresh();
  return account;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the panel says who is signed in', (tester) async {
    final account = await _account(
      FakeAccountCookies(value: FakeAccountCookies.signedIn),
      info: const YtAccountInfo(name: 'Rina Santos', handle: '@rina'),
    );
    addTearDown(account.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: AccountPanel(account: account, onSignIn: () async => true),
          ),
        ),
      ),
    );
    expect(find.text('Signed in as Rina Santos'), findsOneWidget);
    expect(find.text('@rina'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
  });

  testWidgets('until the name is known it still says signed in', (
    tester,
  ) async {
    final account = await _account(
      FakeAccountCookies(value: FakeAccountCookies.signedIn),
    );
    addTearDown(account.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: AccountPanel(account: account, onSignIn: () async => true),
          ),
        ),
      ),
    );
    expect(find.text('Signed in to YouTube Music'), findsOneWidget);
  });

  testWidgets('signed out, the panel offers to sign in', (tester) async {
    final account = await _account(FakeAccountCookies());
    addTearDown(account.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: AccountPanel(account: account, onSignIn: () async => true),
          ),
        ),
      ),
    );
    expect(find.text('Sign in with Google'), findsOneWidget);
    expect(find.textContaining('Signed in'), findsNothing);
  });

  testWidgets(
    'on a short phone the sheet scrolls and still reaches the button',
    (tester) async {
      tester.view.physicalSize = const Size(720, 1280);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final account = await _account(FakeAccountCookies());
      addTearDown(account.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider<YtAccountProvider>.value(
          value: account,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showYtAccountSheet(context),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('YOUR DATA IS SAFE'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Sign in with Google'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Sign in with Google'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the debug screen shows the session, the cookies and the feed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(780, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final cookies = FakeAccountCookies(
      value: 'SAPISID=secret; SID=secret2',
      google: 'SID=1',
    );
    final account = await _account(
      cookies,
      info: const YtAccountInfo(name: 'Rina Santos'),
    );
    addTearDown(account.dispose);
    final feed = AccountFeedProvider(loader: (_) async => const []);
    addTearDown(feed.dispose);
    await feed.refresh(account);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<YtAccountProvider>.value(value: account),
          ChangeNotifierProvider<AccountFeedProvider>.value(value: feed),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: DebugScreen(monitor: YoutubeAccessMonitor()),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.scrollUntilVisible(
      find.text('YOUTUBE MUSIC ACCOUNT'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Rina Santos'), findsOneWidget);
    expect(find.text('SAPISID, SID'), findsOneWidget);
    expect(find.textContaining('secret'), findsNothing, reason: 'names only');
    expect(find.text('YouTube Music returned no songs'), findsOneWidget);
    expect(find.text('Check again'), findsOneWidget);
  });
}
