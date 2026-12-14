import 'package:flutter/material.dart';

import '../../providers/profile_provider.dart';
import '../../theme/kuro_colors.dart';
import '../profile/image_crop_screen.dart';
import '../profile/profile_parts.dart';
import '../settings/settings_widgets.dart';
import 'onboarding_chrome.dart';

/// Second step: who is listening. A name and a round photo (both optional, both
/// kept on this phone), and one useful setting: whether downloads wait for
/// Wi-Fi. The name is saved when the listener continues. The banner is chosen
/// later, from the profile page.
class ProfileStep extends StatelessWidget {
  const ProfileStep({
    super.key,
    required this.profile,
    required this.nameController,
    required this.wifiOnly,
    required this.onWifiOnly,
    this.onPickFailed,
  });

  final ProfileProvider profile;
  final TextEditingController nameController;

  /// Whether downloads wait for Wi-Fi, and how to change it.
  final bool wifiOnly;
  final ValueChanged<bool> onWifiOnly;

  /// Called when the photos could not be opened.
  final VoidCallback? onPickFailed;

  Future<void> _pickPhoto(BuildContext context) async {
    final navigator = Navigator.of(context);
    try {
      await profile.changePicture(
        crop: (path) => cropPhoto(
          navigator,
          path,
          aspectRatio: 1,
          circle: true,
          title: 'Crop photo',
        ),
      );
    } catch (_) {
      onPickFailed?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return ListenableBuilder(
      listenable: profile,
      builder: (context, _) {
        final photo = profile.picturePath;
        return ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          children: [
            const OnboardingHeader(
              kicker: '01 · YOU',
              title: 'Make it\nyours.',
              subtitle: 'Add your name and a photo. They stay on this phone.',
            ),
            const SizedBox(height: 28),
            Center(
              child: Semantics(
                button: true,
                label: photo == null ? 'Add photo' : 'Change photo',
                child: GestureDetector(
                  onTap: () => _pickPhoto(context),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ListenableBuilder(
                        listenable: nameController,
                        builder: (context, _) => ProfileAvatar(
                          initial: _initialOf(nameController.text),
                          imagePath: photo,
                          size: 104,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        photo == null ? 'Add a photo' : 'Change photo',
                        style: TextStyle(
                          color: kuro.inkSecondary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 26),
            TextField(
              controller: nameController,
              maxLength: ProfileProvider.maxNameLength,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                hintText: 'What should KURO call you?',
                counterText: '',
              ),
            ),
            const SizedBox(height: 22),
            SettingsSwitchRow(
              icon: Icons.wifi_rounded,
              title: 'Download over Wi-Fi only',
              detail: 'Keeps your mobile data for listening.',
              value: wifiOnly,
              onChanged: onWifiOnly,
            ),
          ],
        );
      },
    );
  }

  static String _initialOf(String name) {
    final clean = name.trim();
    return clean.isEmpty ? '' : clean.characters.first.toUpperCase();
  }
}
