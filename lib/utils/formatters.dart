class Formatters {
  static String formatDuration(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  static String formatDurationFromMs(int ms) {
    return formatDuration(Duration(milliseconds: ms));
  }

  /// "812 KB", "12.4 MB", "1.30 GB": a size in bytes, for people.
  static String formatBytes(int bytes) {
    const mb = 1024 * 1024;
    if (bytes < mb) return '${(bytes / 1024).round()} KB';
    if (bytes < 1024 * mb) return '${(bytes / mb).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * mb)).toStringAsFixed(2)} GB';
  }

  static String formatViews(int? views) {
    if (views == null) return '';
    if (views >= 1000000) {
      return '${(views / 1000000).toStringAsFixed(1)}M';
    } else if (views >= 1000) {
      return '${(views / 1000).toStringAsFixed(1)}K';
    }
    return views.toString();
  }
}
