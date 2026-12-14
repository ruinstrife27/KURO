import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../services/debug_log_service.dart';
import '../../services/yt_account.dart';
import '../../theme/kuro_colors.dart';
import '../glass/glass_kit.dart';
import '../widgets/liquid_glass_toast.dart';

/// Opens the Google sign-in page for YouTube Music. Gives back true when the
/// listener ended up signed in, false when they closed it first.
Future<bool> openYtSignIn(BuildContext context) async {
  final account = context.read<YtAccountProvider>();
  final signedIn = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => YtSignInScreen(account: account),
    ),
  );
  // Whatever the page said, the cookies are the truth.
  await account.refresh();
  final ok = signedIn ?? account.signedIn;
  if (ok) {
    // Say who it is, so the listener sees the sign-in worked.
    await account.loadInfo();
    if (context.mounted) {
      final name = account.info?.name;
      LiquidGlassToast.show(
        context,
        message: name == null
            ? 'Signed in to YouTube Music'
            : 'Signed in as $name',
        icon: Icons.check_circle_outline_rounded,
      );
    }
  }
  return ok;
}

/// Google's own sign-in page inside the app. KURO never sees the password: it
/// only notices, once the page reaches YouTube Music, that the web view now
/// holds a signed-in session.
class YtSignInScreen extends StatefulWidget {
  const YtSignInScreen({super.key, required this.account});

  final YtAccountProvider account;

  /// What to tell the listener who taps "I'm signed in" before the session is
  /// there, from what is known.
  static String explain({
    required bool pageSaysSignedIn,
    required bool googleSession,
    String? problem,
  }) {
    if (pageSaysSignedIn && problem != null) {
      return 'You are signed in on the page, but KURO could not read the '
          'sign-in from this phone\'s web view: $problem.';
    }
    if (pageSaysSignedIn) {
      return 'YouTube says you are signed in, but KURO cannot read the session '
          'yet. Wait a moment and tap again. If it stays like this, Debug > '
          'Overview shows what is missing.';
    }
    if (googleSession) {
      return 'Signed in to Google. Finishing with YouTube Music…';
    }
    return 'Not signed in yet. Finish signing in on the page above.';
  }

  /// A normal phone browser. Google refuses to sign in inside a web view that
  /// says it is one.
  static const userAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';

  /// YouTube's own sign-in address. Visiting it after Google has accepted the
  /// password is what gives the youtube.com side of the browser its session
  /// (the one cookie jar YouTube Music reads), and then it goes on to
  /// YouTube Music.
  static const handoffUrl =
      'https://www.youtube.com/signin?action_handle_signin=true&app=desktop'
      '&hl=en&next=https%3A%2F%2Fmusic.youtube.com%2F';

  /// Google's sign-in page, set to continue through [handoffUrl].
  static const startUrl =
      'https://accounts.google.com/ServiceLogin?ltmpl=music&service=youtube'
      '&uilel=3&hl=en&continue=https%3A%2F%2Fwww.youtube.com%2Fsignin'
      '%3Faction_handle_signin%3Dtrue%26app%3Ddesktop%26hl%3Den'
      '%26next%3Dhttps%253A%252F%252Fmusic.youtube.com%252F';

  @override
  State<YtSignInScreen> createState() => _YtSignInScreenState();
}

class _YtSignInScreenState extends State<YtSignInScreen> {
  late final WebViewController _web;
  Timer? _poll;
  bool _loading = true;
  bool _done = false;
  bool _handedOff = false;

  /// What the YouTube Music page itself says about being signed in: a second
  /// opinion next to the cookies, which the debug screen shows.
  bool _pageSaysSignedIn = false;

  /// What the page is waiting for, shown under the title.
  String _status = '';

  /// How often the cookies are looked at while the page is open. The page does
  /// not always say when the sign-in is finished (it can end on a Google page
  /// that is not YouTube), so the session itself is what is watched.
  static const _pollEvery = Duration(milliseconds: 1500);

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(_pollEvery, (_) => unawaited(_check()));
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(YtSignInScreen.userAgent)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) setState(() => _loading = true);
          },
          onPageFinished: _onPageFinished,
        ),
      )
      ..loadRequest(Uri.parse(YtSignInScreen.startUrl));
  }

  /// Closes the page as soon as the web view holds a signed-in session. When
  /// Google has accepted the password but YouTube has no session yet, YouTube's
  /// own sign-in address is visited once to finish the job.
  Future<void> _check({bool manual = false}) async {
    if (_done) return;
    if (manual) setState(() => _status = 'Checking…');
    await widget.account.refresh();
    if (!mounted || _done) return;
    final account = widget.account;
    if (account.signedIn) {
      _done = true;
      _poll?.cancel();
      Navigator.of(context).pop(true);
      return;
    }
    if (account.needsYoutubeSession && !_handedOff) {
      _handedOff = true;
      DebugLogService().info(
        'Account',
        'Google accepted the sign-in; asking YouTube for its session',
      );
      setState(() => _status = 'Finishing with YouTube Music…');
      unawaited(_web.loadRequest(Uri.parse(YtSignInScreen.handoffUrl)));
      return;
    }
    if (manual) {
      // The page is asked again: it may have finished signing in since the
      // last time it loaded.
      final host = Uri.tryParse(await _web.currentUrl() ?? '')?.host ?? '';
      if (host == 'music.youtube.com') _pageSaysSignedIn = await _pageLoggedIn();
      if (!mounted || _done) return;
      setState(
        () => _status = YtSignInScreen.explain(
          pageSaysSignedIn: _pageSaysSignedIn,
          googleSession: account.googleSession,
          problem: NativeAccountCookies.lastProblem,
        ),
      );
    }
  }

  /// Asks the YouTube Music page whether it is signed in.
  Future<bool> _pageLoggedIn() async {
    try {
      final answer = await _web.runJavaScriptReturningResult(
        "(function(){try{return (window.ytcfg && ytcfg.get && "
        "ytcfg.get('LOGGED_IN')) ? 'yes' : 'no';}catch(e){return 'no';}})()",
      );
      return answer.toString().contains('yes');
    } catch (_) {
      return false;
    }
  }

  Future<void> _onPageFinished(String url) async {
    if (mounted) setState(() => _loading = false);
    final host = Uri.tryParse(url)?.host ?? '';
    DebugLogService().info('Account', 'Sign-in page loaded: $host');
    if (host == 'music.youtube.com') {
      _pageSaysSignedIn = await _pageLoggedIn();
      DebugLogService().info(
        'Account',
        'YouTube Music page says signed in: ${_pageSaysSignedIn ? 'yes' : 'no'}',
      );
    }
    // A sign-in that ends on a plain Google page is taken on through YouTube's
    // sign-in address, which is where the session this app needs is completed.
    if (!_handedOff &&
        (host == 'myaccount.google.com' || host == 'www.google.com')) {
      _handedOff = true;
      unawaited(_web.loadRequest(Uri.parse(YtSignInScreen.handoffUrl)));
    }
    await _check();
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Scaffold(
      backgroundColor: kuro.background,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
              child: Row(
                children: [
                  GlassIconButton(
                    icon: Icons.close_rounded,
                    label: 'Close',
                    size: 44,
                    onTap: () => Navigator.of(context).pop(false),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Sign in to YouTube Music',
                      style: TextStyle(
                        color: kuro.ink,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_loading)
              LinearProgressIndicator(
                minHeight: 2,
                color: kuro.ink,
                backgroundColor: Colors.transparent,
              ),
            if (_status.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                child: Text(
                  _status,
                  style: TextStyle(color: kuro.inkSecondary, fontSize: 14),
                ),
              ),
            Expanded(child: WebViewWidget(controller: _web)),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: GlassButton(
                label: 'I\'m signed in',
                icon: Icons.check_rounded,
                expand: true,
                onTap: () => _check(manual: true),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
