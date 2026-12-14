import 'dart:async';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../../providers/library_provider.dart';
import '../../providers/library_sync_provider.dart';
import '../../providers/profile_provider.dart';
import '../../services/yt_account.dart';
import '../../theme/kuro_colors.dart';
import '../settings/settings_widgets.dart';
import '../widgets/kuro_loader.dart';
import '../widgets/liquid_glass_toast.dart';
import 'account_panel.dart';

/// Fetches a picture from its address, or null when it cannot be had.
typedef PictureDownload = Future<List<int>?> Function(String url);

Future<List<int>?> _fetch(String url) async {
  final response = await http
      .get(Uri.parse(url))
      .timeout(const Duration(seconds: 12));
  return response.statusCode == 200 ? response.bodyBytes : null;
}

/// The signed-in Google account on the Profile page: who it is (name, handle
/// and picture), a button that takes that name and picture for the profile, and
/// the library sync. Nothing is taken unless the listener taps for it.
class AccountProfileCard extends StatelessWidget {
  const AccountProfileCard({
    super.key,
    required this.onOpenAccount,
    this.download,
  });

  /// Opens the account sheet (sign out, what is kept).
  final VoidCallback onOpenAccount;

  /// Replaces the picture download. For tests.
  final PictureDownload? download;

  @override
  Widget build(BuildContext context) {
    final account = context.watch<YtAccountProvider>();
    final info = account.info;
    final sync = context.watch<LibrarySyncProvider?>();
    final kuro = context.kuro;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsCard(
          children: [
            SettingsRow(
              title: info == null ? 'Signed in to YouTube Music' : info.name,
              detail:
                  info?.handle ??
                  (info == null ? 'Getting your account…' : 'YouTube Music'),
              onTap: onOpenAccount,
              leading: AccountAvatar(url: info?.photoUrl, size: 40),
            ),
            SettingsRow(
              title: 'Use my Google name and photo',
              icon: Icons.badge_outlined,
              detail: info == null
                  ? 'Available once YouTube says who you are'
                  : 'Replaces your name and photo here. Change them back any time.',
              chevron: false,
              onTap: () => _useGoogle(context, account),
            ),
            if (sync != null)
              SettingsRow(
                title: 'Sync my library',
                icon: Icons.sync_rounded,
                detail: _syncLine(sync),
                chevron: false,
                trailing: sync.syncing
                    ? KuroLoader(
                        size: 20,
                        color: kuro.accent,
                        semanticLabel: 'Syncing',
                      )
                    : null,
                onTap: sync.syncing ? null : () => _sync(context, sync),
              ),
          ],
        ),
        const SizedBox(height: 10),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: AccountPromises(compact: true),
        ),
      ],
    );
  }

  static String _syncLine(LibrarySyncProvider sync) {
    if (sync.syncing) return sync.progress;
    if (sync.error != null) {
      return 'Could not sync: ${sync.error}. Tap to try again.';
    }
    final last = sync.lastSync;
    if (last == null) {
      return 'Copy your liked songs and playlists onto this phone';
    }
    return 'Synced ${_ago(last)}'
        '${sync.summary.isEmpty ? '' : ' · ${sync.summary}'}';
  }

  static String _ago(DateTime at) {
    final d = DateTime.now().difference(at);
    if (d.inMinutes < 1) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    if (d.inHours < 24) return '${d.inHours} h ago';
    return '${d.inDays} d ago';
  }

  void _sync(BuildContext context, LibrarySyncProvider sync) {
    final account = context.read<YtAccountProvider>();
    final library = context.read<LibraryProvider>();
    unawaited(sync.sync(account, library));
  }

  Future<void> _useGoogle(
    BuildContext context,
    YtAccountProvider account,
  ) async {
    final profile = context.read<ProfileProvider>();
    final info = account.info;
    if (info == null) {
      await account.loadInfo();
      if (!context.mounted) return;
      LiquidGlassToast.show(
        context,
        message: account.info == null
            ? 'YouTube has not said who you are yet'
            : 'Tap again to use it',
        icon: Icons.hourglass_empty_rounded,
      );
      return;
    }
    final result = await profile.useGoogleInfo(
      info,
      download: download ?? _fetch,
    );
    if (!context.mounted) return;
    LiquidGlassToast.show(
      context,
      message: result == GoogleProfileResult.nameAndPhoto
          ? 'Profile now uses your Google name and photo'
          : 'Name taken; the photo could not be fetched',
      icon: Icons.check_circle_outline_rounded,
    );
  }
}
