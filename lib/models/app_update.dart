/// A published release of KURO, as the releases API describes it.
///
/// KURO is installed from an APK rather than a store, so nothing tells the
/// listener when a newer build exists. This is what was found out there, ready
/// to be held against the running version.
class AppUpdate {
  const AppUpdate({
    required this.version,
    required this.title,
    required this.notes,
    required this.pageUrl,
    this.apkUrl,
    this.apkSizeBytes,
    this.publishedAt,
  });

  /// The version the release is of, without a leading `v` ("1.1.0").
  final String version;

  /// What the release calls itself, or its tag when it was given no name.
  final String title;

  /// The release's own words about what changed, as written.
  final String notes;

  /// The release page, opened when the listener chooses to update.
  final String pageUrl;

  /// The APK hung on the release, when one is attached.
  final String? apkUrl;

  /// Byte size of [apkUrl] when GitHub's release asset reports it.
  final int? apkSizeBytes;

  /// When the release went out, when the answer says.
  final DateTime? publishedAt;

  /// A release from the API, or null when it is missing the tag or the page
  /// link, without which there is nothing to compare or to open.
  static AppUpdate? fromMap(Map<String, dynamic> map) {
    final tag = (map['tag_name'] ?? '').toString().trim();
    final page = (map['html_url'] ?? '').toString().trim();
    if (tag.isEmpty || page.isEmpty) return null;

    final name = (map['name'] ?? '').toString().trim();
    final published = DateTime.tryParse((map['published_at'] ?? '').toString());
    final apk = _apk(map['assets']);

    return AppUpdate(
      version: tag.toLowerCase().startsWith('v') ? tag.substring(1) : tag,
      title: name.isEmpty ? tag : name,
      notes: (map['body'] ?? '').toString().trim(),
      pageUrl: page,
      apkUrl: apk.url,
      apkSizeBytes: apk.sizeBytes,
      publishedAt: published,
    );
  }

  /// The first APK among the release's files, with its size if reported. Other
  /// files (a checksum, source archives GitHub adds by itself) are ignored.
  static ({String? url, int? sizeBytes}) _apk(Object? assets) {
    if (assets is! List) return (url: null, sizeBytes: null);
    for (final asset in assets) {
      if (asset is! Map) continue;
      final url = asset['browser_download_url'];
      final name = (asset['name'] ?? '').toString().toLowerCase();
      if (url is String && url.isNotEmpty && name.endsWith('.apk')) {
        final rawSize = asset['size'];
        final parsedSize = rawSize is int
            ? rawSize
            : int.tryParse('${rawSize ?? ''}');
        return (
          url: url,
          sizeBytes: (parsedSize != null && parsedSize > 0) ? parsedSize : null,
        );
      }
    }
    return (url: null, sizeBytes: null);
  }
}
