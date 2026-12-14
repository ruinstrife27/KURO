// Checks that every Android resource the app names in a string survives the
// release build. Run from the project root:
//
//   dart run tool/check_android_resources.dart
//
// Exits with 1 and says what to add to android/app/src/main/res/raw/keep.xml.

import 'dart:io';

import 'android_resource_audit.dart';

/// Audits the project at [root].
ResourceAuditResult auditProject(String root) {
  final res = Directory('$root/android/app/src/main/res');
  final resourcePaths = <String>[
    if (res.existsSync())
      for (final f in res.listSync(recursive: true))
        if (f is File) f.path,
  ];

  String read(File f) => f.readAsStringSync();
  Iterable<File> files(String dir, String ext) {
    final d = Directory('$root/$dir');
    if (!d.existsSync()) return const [];
    return d
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith(ext));
  }

  final code = [
    for (final f in files('lib', '.dart')) read(f),
    for (final f in files('android/app/src/main/kotlin', '.kt')) read(f),
  ];
  final xml = [
    for (final f in files('android/app/src/main', '.xml'))
      if (!f.path.replaceAll(r'\', '/').endsWith('/raw/keep.xml')) read(f),
  ];
  final keep = File('${res.path}/raw/keep.xml');
  return AndroidResourceAudit.audit(
    resourcePaths: resourcePaths,
    codeSources: code,
    xmlSources: xml,
    keepXml: keep.existsSync() ? read(keep) : '',
  );
}

void main(List<String> args) {
  final result = auditProject(args.isNotEmpty ? args.first : '.');
  if (result.ok) {
    stdout.writeln('Android resources: every resource named in code is kept.');
    return;
  }
  stderr.writeln(result.describe());
  exitCode = 1;
}
