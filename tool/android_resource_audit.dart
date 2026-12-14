/// Finds Android resources that a release build can lose.
///
/// The release shrinker removes resources nothing seems to use. A resource that
/// the app asks for only by its name in a string (a notification icon, a media
/// control icon) looks unused to it, so it is removed and the feature quietly
/// breaks in release. Such a resource must be listed in `res/raw/keep.xml`.
///
/// This is the pure part: it works on text, so it can be tested. The command
/// line wrapper is `tool/check_android_resources.dart`, and a test runs it on
/// the real project, so a forgotten keep rule fails `flutter test`.
library;

/// What an audit found.
class ResourceAuditResult {
  const ResourceAuditResult({
    this.unkept = const [],
    this.staleKeeps = const [],
  });

  /// Resources named in code, used nowhere else, and not in the keep file.
  final List<String> unkept;

  /// Entries of the keep file that point at a resource that does not exist.
  final List<String> staleKeeps;

  bool get ok => unkept.isEmpty && staleKeeps.isEmpty;

  /// A message for a person to act on; empty when [ok].
  String describe() {
    final out = StringBuffer();
    for (final r in unkept) {
      out.writeln(
        '$r is named in code but not listed in res/raw/keep.xml. The release '
        'build will remove it. Add @$r to tools:keep.',
      );
    }
    for (final r in staleKeeps) {
      out.writeln(
        'res/raw/keep.xml keeps @$r but no such resource exists. Remove it or '
        'add the resource.',
      );
    }
    return out.toString().trimRight();
  }
}

class AndroidResourceAudit {
  const AndroidResourceAudit._();

  /// The kinds of resource a string can name.
  static const types = ['drawable', 'mipmap', 'raw', 'xml', 'layout'];

  /// `type/name` for each file under `res/`, from paths such as
  /// `res/drawable-v21/ic_x.xml` or `res/mipmap-hdpi/ic_launcher.png`. Folders
  /// of other kinds (values, anim) are ignored.
  static Set<String> resourceNames(Iterable<String> paths) {
    final names = <String>{};
    for (final raw in paths) {
      final parts = raw.replaceAll(r'\', '/').split('/');
      final resIndex = parts.lastIndexOf('res');
      if (resIndex < 0 || resIndex + 2 >= parts.length) continue;
      final type = parts[resIndex + 1].split('-').first;
      if (!types.contains(type)) continue;
      final file = parts.last;
      final dot = file.indexOf('.');
      final name = dot < 0 ? file : file.substring(0, dot);
      if (name.isNotEmpty) names.add('$type/$name');
    }
    return names;
  }

  /// The resources among [resources] that [source] names in a string: the bare
  /// name (`'ic_kuro_notification'`), `'drawable/ic_x'` or `'@drawable/ic_x'`.
  static Set<String> namedIn(String source, Set<String> resources) {
    final found = <String>{};
    for (final r in resources) {
      final slash = r.indexOf('/');
      final type = r.substring(0, slash);
      final name = r.substring(slash + 1);
      final pattern = RegExp('[\'"]@?(?:$type/)?${RegExp.escape(name)}[\'"]');
      if (pattern.hasMatch(source)) found.add(r);
    }
    return found;
  }

  /// The `type/name` resources an XML file refers to with `@type/name`.
  static Set<String> usedInXml(String xml) => {
    for (final m in RegExp(
      '@(${types.join('|')})/([A-Za-z0-9_]+)',
    ).allMatches(xml))
      '${m.group(1)}/${m.group(2)}',
  };

  /// The resources the keep file lists in `tools:keep`.
  static Set<String> keptIn(String keepXml) {
    final match = RegExp(r'tools:keep\s*=\s*"([^"]*)"').firstMatch(keepXml);
    if (match == null) return {};
    return {
      for (final item in match.group(1)!.split(','))
        if (item.trim().startsWith('@')) item.trim().substring(1),
    };
  }

  /// Checks the project: [resourcePaths] are the files under `res/`,
  /// [codeSources] the Dart and Kotlin text, [xmlSources] the manifest and
  /// resource XML (where `@type/name` is understood by the shrinker), and
  /// [keepXml] the keep file.
  static ResourceAuditResult audit({
    required Iterable<String> resourcePaths,
    required Iterable<String> codeSources,
    required Iterable<String> xmlSources,
    required String keepXml,
  }) {
    final resources = resourceNames(resourcePaths);
    final named = <String>{};
    for (final code in codeSources) {
      named.addAll(namedIn(code, resources));
    }
    final used = <String>{};
    for (final xml in xmlSources) {
      used.addAll(usedInXml(xml));
    }
    final kept = keptIn(keepXml);
    return ResourceAuditResult(
      unkept: [
        for (final r in named.toList()..sort())
          if (!used.contains(r) && !kept.contains(r)) r,
      ],
      staleKeeps: [
        for (final r in kept.toList()..sort())
          if (!resources.contains(r)) r,
      ],
    );
  }
}
