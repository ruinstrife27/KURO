import 'package:flutter/material.dart';

import '../../providers/permissions_state.dart';
import '../permissions/permission_rows.dart';
import 'onboarding_chrome.dart';

/// Fifth step: what KURO needs from the phone, said plainly before anything is
/// asked. Only notifications can be allowed here; the rest is shown so nothing
/// is a surprise. Settings shows the same list later.
class PermissionsStep extends StatelessWidget {
  const PermissionsStep({super.key, required this.state});

  final PermissionsState state;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      children: [
        const OnboardingHeader(
          kicker: '05 · ALLOW',
          title: 'Two things\nto switch on.',
          subtitle: 'KURO asks for very little. Here is all of it, and why. You can change any of it later in Settings.',
        ),
        PermissionsPanel(state: state),
      ],
    );
  }
}
