import '../models/year_wrapped.dart';
import '../providers/library_provider.dart';
import 'download_notification_service.dart';
import 'storage_service.dart';

/// Fires a local notification at most once per calendar year during the
/// Wrapped drop window (Dec 1 – Jan 7) once the listener has qualifying history.
class WrappedNotificationCoordinator {
  WrappedNotificationCoordinator({
    StorageService? storage,
    DateTime Function()? clock,
    Future<bool> Function({required int year, String? topArtist})? send,
  }) : _storage = storage ?? StorageService(),
       _clock = clock ?? DateTime.now,
       _send = send ?? DownloadNotificationService.instance.showWrappedReady;

  final StorageService _storage;
  final DateTime Function() _clock;
  final Future<bool> Function({required int year, String? topArtist}) _send;

  Future<bool> maybeNotify(LibraryProvider library) async {
    if (library.isLoading) return false;
    final now = _clock();
    if (!WrappedSchedule.isDropWindow(now)) return false;

    final targetYear = WrappedSchedule.targetYear(now);
    final summary = library.wrappedForYear(targetYear);
    if (!summary.hasEnoughForBanner) return false;

    final alreadyNotified = await _storage.loadNotifiedWrappedYear();
    if (alreadyNotified == targetYear) return false;

    final topArtist = summary.topArtists.isNotEmpty
        ? summary.topArtists.first.name
        : null;
    final sent = await _send(year: targetYear, topArtist: topArtist);
    if (sent) {
      await _storage.markWrappedNotifiedForYear(targetYear);
    }
    return sent;
  }
}
