import 'package:flutter/material.dart';

import '../../services/yt_account.dart';
import '../../theme/kuro_colors.dart';
import '../glass/glass_kit.dart';

/// What signing in gives, and, said plainly, what happens to the listener's
/// data. Shown before signing in (so the choice is informed) and again once
/// signed in. The promises are true to the code: the sign-in headers are built
/// only for requests to YouTube, and the library is only read.
class AccountPromises extends StatelessWidget {
  const AccountPromises({super.key, this.compact = false});

  /// Shorter, for a footer.
  final bool compact;

  static const benefits = <(IconData, String)>[
    (
      Icons.library_music_outlined,
      'Your liked songs and playlists from YouTube Music, copied into KURO',
    ),
    (Icons.auto_awesome_rounded, 'Recommendations from your own YouTube Music'),
    (
      Icons.history_rounded,
      'What you played on YouTube Music helps pick what KURO suggests',
    ),
    (
      Icons.explicit_outlined,
      'Age-restricted songs play as themselves, not as another upload',
    ),
  ];

  static const promises = <(IconData, String, String)>[
    (
      Icons.lock_outline_rounded,
      'Your password stays with Google',
      'You sign in on Google\'s own page. KURO never sees or stores your password.',
    ),
    (
      Icons.phone_android_rounded,
      'Your data stays on this phone',
      'Your sign-in is kept by this phone\'s web view and is sent only to YouTube, to ask for your music. It is never sent to KURO or to anyone else.',
    ),
    (
      Icons.visibility_outlined,
      'KURO changes nothing unless you ask',
      'Your liked songs, playlists and history are only read, and copied onto this phone. Nothing in your Google account is changed, unless you switch on "Send my likes to YouTube" in Settings: then a song you like or un-like in KURO is liked or un-liked there too, and nothing else.',
    ),
    (
      Icons.logout_rounded,
      'Leave any time',
      'Signing out removes the sign-in from this phone. The songs and playlists you copied stay.',
    ),
  ];

  /// The one-line version, for under a card.
  static const short =
      'Read-only unless you switch on sending your likes. Your sign-in stays on '
      'this phone and goes only to YouTube. Nothing is shared with KURO or '
      'anyone else.';

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    if (compact) {
      return Text(
        short,
        style: TextStyle(color: kuro.inkMuted, fontSize: 13, height: 1.35),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (icon, text) in benefits)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 22, color: kuro.ink),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    text,
                    style: TextStyle(
                      color: kuro.ink,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 6),
        Text(
          'YOUR DATA IS SAFE',
          style: TextStyle(
            color: kuro.inkMuted,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 10),
        for (final (icon, title, text) in promises)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 20, color: kuro.inkSecondary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: kuro.ink,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        text,
                        style: TextStyle(
                          color: kuro.inkSecondary,
                          fontSize: 13.5,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// What signing in with a Google account does, said plainly, and the buttons to
/// sign in or out. Opened from Profile and from Settings.
class AccountPanel extends StatelessWidget {
  const AccountPanel({
    super.key,
    required this.account,
    required this.onSignIn,
    this.showSignOut = true,
  });

  final YtAccountProvider account;

  /// Opens the sign-in page; true when the listener is signed in afterwards.
  final Future<bool> Function() onSignIn;

  /// Whether a signed-in listener is offered "Sign out" here.
  final bool showSignOut;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return ListenableBuilder(
      listenable: account,
      builder: (context, _) {
        final signedIn = account.signedIn;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (signedIn)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Row(
                  children: [
                    AccountAvatar(url: account.info?.photoUrl),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            account.info == null
                                ? 'Signed in to YouTube Music'
                                : 'Signed in as ${account.info!.name}',
                            style: TextStyle(
                              color: kuro.ink,
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (account.info?.handle != null)
                            Text(
                              account.info!.handle!,
                              style: TextStyle(
                                color: kuro.inkSecondary,
                                fontSize: 14,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            const AccountPromises(),
            const SizedBox(height: 4),
            if (signedIn && showSignOut)
              GlassButton(
                label: 'Sign out',
                icon: Icons.logout_rounded,
                expand: true,
                onTap: () => account.signOut(),
              )
            else if (!signedIn)
              GlassButton(
                label: 'Sign in with Google',
                icon: Icons.account_circle_outlined,
                expand: true,
                onTap: () => onSignIn(),
              ),
          ],
        );
      },
    );
  }
}

/// The account picture, or a plain person icon until it is known (or when it
/// cannot be loaded).
class AccountAvatar extends StatelessWidget {
  const AccountAvatar({super.key, this.url, this.size = 44});

  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    final fallback = Icon(
      Icons.account_circle_rounded,
      color: kuro.ink,
      size: size,
    );
    final photo = url;
    if (photo == null) return fallback;
    return ClipOval(
      child: Image.network(
        photo,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}
