import '../models/app_update.dart';
import 'storage_service.dart';
import 'update_checker.dart';
import 'update_rules.dart';

/// What a build says it brought, once it is the build that runs.
///
/// The words are kept locally when the listener taps Update in the old build
/// (so the sheet works offline with no network fetch). When the listener
/// installs a newer APK directly from GitHub without tapping Update first,
/// [takeFull] compares [current] against the last seen app version and fetches
/// the matching tag's release notes once.
class WhatsNew {
  WhatsNew({
    StorageService? storage,
    Future<(LatestOutcome, AppUpdate?)> Function(String version)? fetchRelease,
  }) : _storage = storage ?? StorageService(),
       _fetchRelease = fetchRelease;

  final StorageService _storage;
  final Future<(LatestOutcome, AppUpdate?)> Function(String version)?
  _fetchRelease;

  /// Keeps [update]'s words for the build that is about to be installed.
  Future<void> remember(AppUpdate update) async {
    await _storage.savePendingUpdate(
      version: update.version,
      notes: update.notes,
    );
    final trimmed = update.notes.trim();
    if (UpdateRules.parseNotes(trimmed).isNotEmpty) {
      await _storage.saveCachedReleaseNotes(
        version: update.version,
        notes: trimmed,
      );
    }
  }

  /// Summarised words kept locally before install (up to 8 lines), or null.
  Future<String?> take({required String current}) async {
    final full = await takeFull(
      current: current,
      allowRemoteFallback: _fetchRelease != null,
    );
    if (full == null) return null;
    final notes = UpdateRules.summarise(full);
    return notes.isEmpty ? null : notes;
  }

  /// Full release notes to show now (preserving all items for expandable
  /// rendering in `ReleaseNotesView`), or null.
  Future<String?> takeFull({
    required String current,
    bool allowRemoteFallback = true,
  }) async {
    final kept = await _storage.loadPendingUpdate();
    if (kept != null) {
      final version = kept['version']!;
      if (UpdateRules.isNewer(version, current)) return null;

      await _storage.clearPendingUpdate();
      await _storage.saveLastSeenVersion(current);
      if (UpdateRules.compare(version, current) != 0) return null;

      final raw = (kept['notes'] ?? '').trim();
      if (UpdateRules.parseNotes(raw).isEmpty) return null;
      await _storage.saveCachedReleaseNotes(version: current, notes: raw);
      return raw;
    }

    final lastSeen = await _storage.loadLastSeenVersion();
    if (lastSeen == null || lastSeen.trim().isEmpty) {
      // First run on this phone: record the version quietly without popping a
      // "What's new" sheet over first-launch onboarding.
      await _storage.saveLastSeenVersion(current);
      return null;
    }

    if (!UpdateRules.isNewer(current, lastSeen)) {
      if (UpdateRules.compare(current, lastSeen) != 0) {
        await _storage.saveLastSeenVersion(current);
      }
      return null;
    }

    // Direct sideload upgrade: current > lastSeen, with no locally saved notes.
    if (!allowRemoteFallback) return null;
    final loader = _fetchRelease ?? UpdateChecker().forTag;
    final (outcome, release) = await loader(current);
    if (outcome == LatestOutcome.unreachable) {
      // Still offline right after installing: keep lastSeen so the next online
      // launch can still show what changed.
      return null;
    }
    await _storage.saveLastSeenVersion(current);
    final raw = (release?.notes ?? '').trim();
    if (UpdateRules.parseNotes(raw).isEmpty) return null;
    await _storage.saveCachedReleaseNotes(version: current, notes: raw);
    return raw;
  }

  /// Returns release notes for [version] from local cache first, falling back
  /// to GitHub Releases tag lookup (and caching the result) when online.
  Future<String?> notesForVersion(
    String version, {
    bool allowNetwork = true,
  }) async {
    final cached = await _storage.loadCachedReleaseNotes(version);
    if (cached != null && UpdateRules.parseNotes(cached).isNotEmpty) {
      return cached;
    }
    if (!allowNetwork) return null;
    final loader = _fetchRelease ?? UpdateChecker().forTag;
    final (outcome, release) = await loader(version);
    if (outcome != LatestOutcome.found || release == null) return null;
    final raw = release.notes.trim();
    if (UpdateRules.parseNotes(raw).isEmpty) return null;
    await _storage.saveCachedReleaseNotes(version: version, notes: raw);
    return raw;
  }
}
