import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/app_update.dart';
import 'storage_service.dart';
import 'update_rules.dart';

/// What asking GitHub for the newest release came to.
enum LatestOutcome {
  /// A published release was read.
  found,

  /// GitHub answered, but there is nothing to install: no release has been
  /// published yet, or the newest one is a draft or a pre-release.
  none,

  /// GitHub could not be reached, or its answer could not be read.
  unreachable,
}

/// Asks GitHub whether a newer KURO has been released.
///
/// KURO is side-loaded, so nothing else would tell the listener. The check is
/// one unauthenticated GET, at most once a day, and every failure is quiet: an
/// app that cannot reach GitHub must still start and play.
class UpdateChecker {
  static final UpdateChecker _instance = UpdateChecker._internal();
  factory UpdateChecker() => _instance;
  UpdateChecker._internal() : _client = null;

  /// A checker that talks through [client] (tests).
  UpdateChecker.withClient(http.Client client) : _client = client;

  final http.Client? _client;
  final StorageService _storage = StorageService();

  /// Where KURO's releases are published.
  static const repo = 'ruinstrife27/KURO';

  /// The newest release that is neither a draft nor a pre-release; GitHub
  /// decides which one that is.
  static final Uri latestUri = Uri.https(
    'api.github.com',
    '/repos/$repo/releases/latest',
  );

  /// Release lookup URI for a specific tag name (e.g. `v1.1.0` or `1.1.0`).
  static Uri tagUri(String tag) =>
      Uri.https('api.github.com', '/repos/$repo/releases/tags/$tag');

  static const _timeout = Duration(seconds: 8);

  /// GitHub turns away callers that do not name themselves.
  static const _headers = {
    'Accept': 'application/vnd.github+json',
    'User-Agent': 'KURO-Music',
  };

  /// The newest published release, and what the asking came to. A repository
  /// with no releases answers 404, which is an answer, not a failure: there is
  /// simply nothing newer to install.
  Future<(LatestOutcome, AppUpdate?)> latest() => _getRelease(latestUri);

  /// Fetches the GitHub release matching [version] (tries `v<version>` first,
  /// then `<version>`), used to show "What's new" after a direct APK install.
  Future<(LatestOutcome, AppUpdate?)> forTag(String version) async {
    final clean = version.trim().replaceFirst(RegExp(r'^[vV]'), '');
    if (clean.isEmpty) return (LatestOutcome.none, null);
    final primary = await _getRelease(tagUri('v$clean'));
    if (primary.$1 != LatestOutcome.none) return primary;
    return _getRelease(tagUri(clean));
  }

  Future<(LatestOutcome, AppUpdate?)> _getRelease(Uri uri) async {
    try {
      final response =
          await (_client?.get(uri, headers: _headers) ??
                  http.get(uri, headers: _headers))
              .timeout(_timeout);
      if (response.statusCode == 404) return (LatestOutcome.none, null);
      if (response.statusCode != 200) return (LatestOutcome.unreachable, null);

      final map = jsonDecode(response.body);
      if (map is! Map<String, dynamic>) return (LatestOutcome.unreachable, null);
      if (map['draft'] == true || map['prerelease'] == true) {
        return (LatestOutcome.none, null);
      }
      final update = AppUpdate.fromMap(map);
      return update == null
          ? (LatestOutcome.none, null)
          : (LatestOutcome.found, update);
    } catch (_) {
      return (LatestOutcome.unreachable, null);
    }
  }

  /// The update worth bringing up on its own now, or null when there is none,
  /// it was asked about recently (unless [force] is true, such as on a fresh
  /// launch or Home pull-to-refresh), or the listener skipped this one.
  ///
  /// Only a reached GitHub counts as a check: a failed one is not stamped, so
  /// a phone that was offline earlier still asks as soon as it is back online.
  Future<AppUpdate?> pending({
    required String current,
    DateTime? now,
    bool force = false,
  }) async {
    final at = now ?? DateTime.now();
    if (!force) {
      final last = await _storage.loadLastUpdateCheck();
      if (!UpdateRules.shouldCheck(lastCheck: last, now: at)) return null;
    }

    final (outcome, newest) = await latest();
    if (outcome == LatestOutcome.unreachable) return null;
    await _storage.saveLastUpdateCheck(at);
    if (newest == null) return null;

    return UpdateRules.shouldPrompt(
          latest: newest.version,
          current: current,
          skipped: await _storage.loadSkippedUpdate(),
        )
        ? newest
        : null;
  }

  /// Remembers that the listener does not want to be asked about [version]
  /// again. A later release passes [UpdateRules.shouldPrompt] regardless.
  Future<void> skip(String version) => _storage.saveSkippedUpdate(version);
}
