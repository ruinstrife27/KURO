import 'network_kind.dart';
import 'youtube_access.dart';

/// How one finished song went, as far as the number of songs at once cares.
class DownloadSample {
  const DownloadSample({required this.ok, this.blocked = false, this.speed});

  final bool ok;

  /// YouTube refused it.
  final bool blocked;

  /// Bytes a second, when it was fetched whole (see DownloadRecord.speed).
  final double? speed;
}

/// How many songs to fetch at once. Pure, so the rules are easy to test.
///
/// On mobile data, one, so a playlist cannot eat the plan or starve the song
/// that is playing. On Wi-Fi it starts at [wifiStart]. When the last
/// [needSamples] songs at this number all came in fast, one more is tried, up
/// to [wifiMost]: songs that each arrive fast mean the line has room. When
/// they come in slowly, one less, down to [wifiStart]. A refusal from YouTube
/// drops it to one for [calmAfterBlock], because asking harder is what keeps a
/// block going.
abstract final class DownloadConcurrencyRules {
  static const int onMobileData = 1;
  static const int wifiStart = 2;
  static const int wifiMost = 4;
  static const int whileBlocked = 1;

  /// Finished songs at one number before it is changed again.
  static const int needSamples = 3;

  static const Duration calmAfterBlock = Duration(minutes: 3);

  /// A song arriving at least this fast (bytes a second) means there is room.
  static const double fastEnough = 150 * 1024;

  /// Slower than this, the songs are sharing too thin a line.
  static const double tooSlow = 48 * 1024;

  static int next({
    required bool mobileData,
    required bool youtubeBlocking,
    required int current,
    required List<DownloadSample> sinceChange,
    required DateTime now,
    DateTime? lastBlock,
  }) {
    if (mobileData) return onMobileData;
    if (youtubeBlocking) return whileBlocked;
    if (lastBlock != null && now.difference(lastBlock) < calmAfterBlock) {
      return whileBlocked;
    }
    if (current < wifiStart) return wifiStart;
    if (sinceChange.length < needSamples) return current;
    final recent = sinceChange.sublist(sinceChange.length - needSamples);
    final speeds = [
      for (final s in recent)
        if (s.ok && s.speed != null) s.speed!,
    ];
    // A failure, a reused or carried-on song: not enough to judge by.
    if (speeds.length < needSamples) return current;
    final average = speeds.reduce((a, b) => a + b) / speeds.length;
    if (average >= fastEnough && current < wifiMost) return current + 1;
    if (average < tooSlow && current > wifiStart) return current - 1;
    return current;
  }
}

/// The app's number of songs at once: [DownloadConcurrencyRules] fed with the
/// songs as they finish.
class AdaptiveDownloadLimit {
  AdaptiveDownloadLimit({
    Future<NetworkKind> Function()? network,
    bool Function()? youtubeBlocking,
    DateTime Function()? clock,
  }) : _network = network ?? NetworkType.current,
       _blocking =
           youtubeBlocking ??
           (() => YoutubeAccessMonitor.instance.state == YoutubeAccess.blocked),
       _clock = clock ?? DateTime.now;

  final Future<NetworkKind> Function() _network;
  final bool Function() _blocking;
  final DateTime Function() _clock;

  int _current = DownloadConcurrencyRules.wifiStart;
  final List<DownloadSample> _sinceChange = [];
  DateTime? _lastBlock;

  int get current => _current;

  /// A song finished.
  void record(DownloadSample sample) {
    if (sample.blocked) _lastBlock = _clock();
    _sinceChange.add(sample);
    if (_sinceChange.length > DownloadConcurrencyRules.needSamples * 2) {
      _sinceChange.removeAt(0);
    }
  }

  /// The number for now.
  Future<int> limit() async {
    bool mobile;
    try {
      mobile = await _network() == NetworkKind.cellular;
    } catch (_) {
      return DownloadConcurrencyRules.onMobileData;
    }
    return decide(mobileData: mobile);
  }

  /// [limit] once the network is known.
  int decide({required bool mobileData}) {
    final next = DownloadConcurrencyRules.next(
      mobileData: mobileData,
      youtubeBlocking: _blocking(),
      current: _current,
      sinceChange: _sinceChange,
      now: _clock(),
      lastBlock: _lastBlock,
    );
    // Mobile data is a choice of the moment, not something learnt: Wi-Fi
    // later picks up where it was.
    if (mobileData) return next;
    if (next != _current) {
      _current = next;
      _sinceChange.clear();
    }
    return next;
  }
}
