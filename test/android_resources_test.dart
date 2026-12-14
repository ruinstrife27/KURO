// A resource the app names only in a string (a notification icon) must be in
// res/raw/keep.xml, or the release build removes it and the feature breaks.
// This runs the audit on the real project, so a forgotten rule fails here.

import 'package:flutter_test/flutter_test.dart';

import '../tool/android_resource_audit.dart';
import '../tool/check_android_resources.dart';

const _keep = '''
<resources xmlns:tools="http://schemas.android.com/tools"
    tools:keep="@drawable/ic_a, @drawable/ic_b" />
''';

const _paths = [
  'app/src/main/res/drawable/ic_a.xml',
  'app/src/main/res/drawable-v21/ic_b.xml',
  'app/src/main/res/drawable/ic_c.png',
  'app/src/main/res/mipmap-hdpi/ic_launcher.png',
  'app/src/main/res/values/styles.xml',
  'app/src/main/res/raw/keep.xml',
];

void main() {
  group('resourceNames', () {
    test('reads the kind and name, whatever the qualifier', () {
      expect(AndroidResourceAudit.resourceNames(_paths), {
        'drawable/ic_a',
        'drawable/ic_b',
        'drawable/ic_c',
        'mipmap/ic_launcher',
        'raw/keep',
      });
    });

    test('a nine-patch keeps only the name', () {
      expect(
        AndroidResourceAudit.resourceNames(['res/drawable/bubble.9.png']),
        {'drawable/bubble'},
      );
    });
  });

  group('namedIn', () {
    final all = AndroidResourceAudit.resourceNames(_paths);

    test('finds the bare name and the typed forms', () {
      expect(AndroidResourceAudit.namedIn("icon: 'ic_a'", all), {
        'drawable/ic_a',
      });
      expect(
        AndroidResourceAudit.namedIn("androidIcon: 'drawable/ic_b'", all),
        {'drawable/ic_b'},
      );
      expect(
        AndroidResourceAudit.namedIn("Drawable('@mipmap/ic_launcher')", all),
        {'mipmap/ic_launcher'},
      );
    });

    test('a name inside longer text is not a match', () {
      expect(
        AndroidResourceAudit.namedIn("'ic_a_extra' 'xic_a'", all),
        isEmpty,
      );
    });
  });

  group('audit', () {
    ResourceAuditResult run({
      String code = '',
      String xml = '',
      String keep = _keep,
    }) => AndroidResourceAudit.audit(
      resourcePaths: _paths,
      codeSources: [code],
      xmlSources: [xml],
      keepXml: keep,
    );

    test('a named resource that is kept passes', () {
      expect(run(code: "icon: 'ic_a'").ok, isTrue);
    });

    test('a named resource that is not kept is reported with the fix', () {
      final r = run(code: "icon: 'ic_c'");
      expect(r.unkept, ['drawable/ic_c']);
      expect(r.describe(), contains('@drawable/ic_c'));
      expect(r.ok, isFalse);
    });

    test('a resource the manifest uses is safe without a keep rule', () {
      expect(
        run(
          code: "'ic_launcher'",
          xml: '<application android:icon="@mipmap/ic_launcher" />',
        ).ok,
        isTrue,
      );
    });

    test('a keep rule for a resource that is gone is reported', () {
      final r = run(
        keep: '<r tools:keep="@drawable/ic_a,@drawable/ic_gone" />',
      );
      expect(r.staleKeeps, ['drawable/ic_gone']);
    });

    test('resources nothing names are left alone', () {
      expect(run().ok, isTrue);
    });
  });

  test('the real project keeps every resource it names in a string', () {
    final result = auditProject('.');
    expect(result.ok, isTrue, reason: result.describe());
  });
}
