/// Words for how long ago something was played. Pure: the caller gives the
/// clock.
class PlayedAgo {
  const PlayedAgo._();

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  /// "Just now", "5 min ago", "2 h ago", "Yesterday", "3 days ago", then the
  /// date ("Mar 4", with the year when it is not this one). A time in the
  /// future (a clock that moved back) reads as "Just now".
  static String label(DateTime playedAt, DateTime now) {
    final elapsed = now.difference(playedAt);
    if (elapsed < const Duration(minutes: 1)) return 'Just now';
    if (elapsed < const Duration(hours: 1)) return '${elapsed.inMinutes} min ago';
    if (elapsed < const Duration(hours: 24)) return '${elapsed.inHours} h ago';

    // Past a day, count calendar days so "yesterday" means the day before.
    final days = DateTime(now.year, now.month, now.day).difference(DateTime(playedAt.year, playedAt.month, playedAt.day)).inDays;
    if (days <= 1) return 'Yesterday';
    if (days < 7) return '$days days ago';
    final date = '${_months[playedAt.month - 1]} ${playedAt.day}';
    return playedAt.year == now.year ? date : '$date, ${playedAt.year}';
  }
}
