import 'package:flutter/material.dart';

import '../../providers/permissions_state.dart';
import '../../theme/kuro_colors.dart';
import '../glass/glass_kit.dart';

/// Everything KURO needs from the phone, in plain words, with the ones the
/// listener can change given a button. Used on the introduction's last page and
/// in Settings, so both say the same thing.
///
/// Rebuilds with [state] and checks again when the app is opened after a visit
/// to the phone's settings.
class PermissionsPanel extends StatefulWidget {
  const PermissionsPanel({super.key, required this.state});

  final PermissionsState state;

  @override
  State<PermissionsPanel> createState() => _PermissionsPanelState();
}

class _PermissionsPanelState extends State<PermissionsPanel>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.state.refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    if (lifecycle == AppLifecycleState.resumed) widget.state.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) {
        final state = widget.state;
        final on = state.notificationsOn;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Label('You can change'),
            PermissionRow(
              icon: Icons.notifications_active_rounded,
              title: 'Notifications',
              why:
                  'Play, pause and skip from the lock screen and the notification shade.',
              status: !state.loaded ? null : (on ? 'On' : 'Off'),
              on: on,
              action: on
                  ? null
                  : (state.needsSettings ? 'Open settings' : 'Allow'),
              busy: state.busy,
              onAction: state.allowNotifications,
            ),
            PermissionRow(
              icon: Icons.battery_charging_full_rounded,
              title: 'Unrestricted battery',
              why:
                  'Some phones stop music a few minutes after the screen locks. If yours does, set KURO to "No restrictions" in its battery settings.',
              on: false,
              action: 'Battery settings',
              onAction: () async {
                await state.openSettings();
                return null;
              },
            ),
            const _Label('Already on'),
            const PermissionRow(
              icon: Icons.wifi_rounded,
              title: 'Internet',
              why: 'To stream songs and find lyrics.',
              status: 'On',
              on: true,
            ),
            const PermissionRow(
              icon: Icons.play_circle_outline_rounded,
              title: 'Play in the background',
              why:
                  'Keeps the music going with the screen off or another app open.',
              status: 'On',
              on: true,
            ),
            const PermissionRow(
              icon: Icons.screen_lock_portrait_rounded,
              title: 'Stay awake while playing',
              why: 'So the phone does not drop the audio while it plays.',
              status: 'On',
              on: true,
            ),
          ],
        );
      },
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 22, 0, 4),
    child: Text(
      text,
      style: TextStyle(
        color: context.kuro.inkMuted,
        fontSize: 13,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

/// One thing the app needs: what it is, what it is for, where it stands, and a
/// button when the listener can change it.
class PermissionRow extends StatelessWidget {
  const PermissionRow({
    super.key,
    required this.icon,
    required this.title,
    required this.why,
    required this.on,
    this.status,
    this.action,
    this.onAction,
    this.busy = false,
  });

  final IconData icon;
  final String title;
  final String why;

  /// Allowed (shown with the accent and a tick).
  final bool on;

  /// "On" or "Off"; none while it is still being checked.
  final String? status;

  /// Label of the button, when there is one.
  final String? action;
  final Future<Object?> Function()? onAction;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return Semantics(
      container: true,
      label: '$title${status == null ? '' : ', $status'}',
      // Flat: no box, just the rows under one another with a hairline between.
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: kuro.divider, width: 0.8)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 40,
                    child: Icon(
                      on ? Icons.check_circle_rounded : icon,
                      size: 26,
                      color: on ? kuro.ink : kuro.inkSecondary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        color: kuro.ink,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  if (status != null)
                    Text(
                      status!,
                      style: TextStyle(
                        color: on ? kuro.ink : kuro.inkMuted,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(left: 46, top: 4),
                child: Text(
                  why,
                  style: TextStyle(
                    color: kuro.inkSecondary,
                    fontSize: 14.5,
                    height: 1.35,
                  ),
                ),
              ),
              if (action != null && onAction != null)
                Padding(
                  padding: const EdgeInsets.only(left: 38, top: 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FlatTextButton(
                      label: busy ? 'Waiting' : action!,
                      onTap: busy ? null : () => onAction!(),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
