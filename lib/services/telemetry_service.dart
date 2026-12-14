/// Simple telemetry stub used for build purposes.
/// In the full application this would send metrics to a backend.
class TelemetryService {
  // Singleton pattern
  static final TelemetryService _instance = TelemetryService._internal();
  factory TelemetryService() => _instance;
  TelemetryService._internal();

  /// Record the latency (in ms) of play start.
  Future<void> recordPlayStartLatency(int ms) async {
    // In production this would send to a server; for now just a no‑op.
    // Optionally log for debug builds.
    // ignore: avoid_print
    print('Telemetry: play start latency = $ms ms');
  }

  // Add other telemetry methods as needed.
}