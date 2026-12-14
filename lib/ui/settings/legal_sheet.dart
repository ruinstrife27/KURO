import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../theme/kuro_colors.dart';
import '../glass/glass_kit.dart';
import 'about_sheet.dart' show kuroCreator;

/// Copyright line displayed in KURO's interactive legal notice (GPL-3.0 §5d).
const String kuroCopyrightNotice = 'Copyright © 2026 $kuroCreator';

/// Canonical URL for the GNU General Public License v3.0.
final Uri kuroGplLicenseUri = Uri.parse(
  'https://www.gnu.org/licenses/gpl-3.0.html',
);

/// Opens KURO's Legal & Licences glass sheet.
Future<void> showLegalSheet(BuildContext context, {required String version}) {
  return showGlassSheet<void>(
    context,
    title: 'Legal & licences',
    builder: (_) => LegalSheetBody(version: version),
  );
}

/// Displays copyright, GNU GPL v3.0 warranty & distribution notice,
/// educational/non-affiliation disclaimer, and third-party package licences.
class LegalSheetBody extends StatelessWidget {
  const LegalSheetBody({
    super.key,
    required this.version,
    this.openUrl,
  });

  final String version;

  /// Optional URL launcher hook for widget tests.
  final Future<bool> Function(Uri uri)? openUrl;

  Future<void> _openGpl() async {
    final opener =
        openUrl ??
        ((Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication));
    try {
      await opener(kuroGplLicenseUri);
    } catch (_) {}
  }

  void _openPackageLicenses(BuildContext context) {
    showLicensePage(
      context: context,
      applicationName: 'KURO',
      applicationVersion: version,
      applicationLegalese:
          '$kuroCopyrightNotice · Released under the GNU General Public License v3.0.',
    );
  }

  Widget _sectionHeading(KuroColors kuro, String title) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      title,
      style: TextStyle(
        color: kuro.ink,
        fontSize: 13,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.4,
      ),
    ),
  );

  Widget _paragraph(KuroColors kuro, String body) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      body,
      style: TextStyle(
        color: kuro.inkSecondary,
        fontSize: 13.5,
        height: 1.45,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final kuro = context.kuro;
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 2, 4, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              kuroCopyrightNotice,
              style: TextStyle(
                color: kuro.ink,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            _sectionHeading(kuro, 'FREE SOFTWARE LICENCE (GNU GPL V3.0)'),
            _paragraph(
              kuro,
              'KURO is free software: you can redistribute it and/or modify it '
              'under the terms of the GNU General Public License as published '
              'by the Free Software Foundation, either version 3 of the '
              'License, or (at your option) any later version.',
            ),
            _paragraph(
              kuro,
              'This program is distributed in the hope that it will be useful, '
              'but WITHOUT ANY WARRANTY; without even the implied warranty of '
              'MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the '
              'GNU General Public License for more details.',
            ),
            _sectionHeading(kuro, 'EDUCATIONAL PURPOSE & DISCLAIMER'),
            _paragraph(
              kuro,
              'KURO is an independent, non-commercial open-source project '
              'created for educational and personal research purposes. It is '
              'not affiliated with, endorsed by, or sponsored by Google LLC, '
              'YouTube, or any music rights holder.',
            ),
            _paragraph(
              kuro,
              'KURO does not host, archive, or distribute copyrighted audio or '
              'media files. All media streams, artwork, and metadata remain '
              'the property of their respective copyright owners. Users are '
              'solely responsible for complying with applicable local laws and '
              'third-party Terms of Service.',
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                FlatTextButton(
                  label: 'GNU GPL v3.0 text',
                  fontSize: 14,
                  color: kuro.ink,
                  onTap: _openGpl,
                ),
                FlatTextButton(
                  label: 'Open-source licences',
                  fontSize: 14,
                  bold: false,
                  color: kuro.inkSecondary,
                  onTap: () => _openPackageLicenses(context),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
