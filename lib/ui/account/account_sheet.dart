import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/yt_account.dart';
import '../glass/glass_kit.dart';
import 'account_panel.dart';
import 'yt_sign_in_screen.dart';

/// The optional Google sign-in for YouTube Music, as a sheet: what it is for
/// with the button to sign in, or, when already signed in, who it is and the
/// button to sign out. Used by Profile and by Settings. [signIn] is for tests;
/// it defaults to Google's own sign-in page.
Future<void> showYtAccountSheet(
  BuildContext context, {
  Future<bool> Function(BuildContext context)? signIn,
}) async {
  final account = context.read<YtAccountProvider>();
  final open = signIn ?? openYtSignIn;
  // The web view may have been signed in or out since the app last looked.
  unawaited(account.refresh());
  await showGlassSheet<void>(
    context,
    title: 'YouTube Music',
    // The panel is long (what it gives and what happens to the data), so on a
    // short phone it scrolls inside the sheet.
    builder: (sheet) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(sheet).height * 0.75,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 12),
        child: AccountPanel(account: account, onSignIn: () => open(sheet)),
      ),
    ),
  );
}
