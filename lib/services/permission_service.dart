// Provides platform-aware permission checks for the application.
// It owns permission requests and system-settings deep links; it must not contain UI or business rules.
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

/// Where a permission stands.
enum PermissionAccess {
  /// The listener allowed it (or the system needs no asking).
  granted,

  /// Not allowed yet; the system can still ask.
  denied,

  /// Refused for good: only the phone's settings can allow it now.
  blocked,
}

class PermissionService {
  static final PermissionService _instance = PermissionService._internal();
  factory PermissionService() => _instance;
  PermissionService._internal()
      : _notificationAccess = null,
        _requestNotifications = null,
        _openSettings = null;

  /// A service whose answers come from the given functions, for tests.
  @visibleForTesting
  PermissionService.custom({
    Future<PermissionAccess> Function()? notificationAccess,
    Future<PermissionAccess> Function()? requestNotifications,
    Future<bool> Function()? openSettings,
  })  : _notificationAccess = notificationAccess,
        _requestNotifications = requestNotifications,
        _openSettings = openSettings;

  final Future<PermissionAccess> Function()? _notificationAccess;
  final Future<PermissionAccess> Function()? _requestNotifications;
  final Future<bool> Function()? _openSettings;

  static PermissionAccess _accessOf(PermissionStatus status) {
    if (status.isGranted || status.isProvisional) return PermissionAccess.granted;
    if (status.isPermanentlyDenied || status.isRestricted) return PermissionAccess.blocked;
    return PermissionAccess.denied;
  }

  /// Whether notifications (playback controls on the lock screen) are allowed.
  Future<PermissionAccess> notificationAccess() async {
    final custom = _notificationAccess;
    if (custom != null) return custom();
    if (kIsWeb) return PermissionAccess.denied;
    try {
      return _accessOf(await Permission.notification.status);
    } catch (_) {
      return PermissionAccess.denied;
    }
  }

  /// Asks for notifications (a dialog on Android 13+ and iOS) and says how it went.
  Future<PermissionAccess> requestNotifications() async {
    final custom = _requestNotifications;
    if (custom != null) return custom();
    if (kIsWeb) return PermissionAccess.denied;
    try {
      final status = await Permission.notification.status;
      if (status.isGranted) return PermissionAccess.granted;
      return _accessOf(await Permission.notification.request());
    } catch (e) {
      debugPrint('[PermissionService] Notification permission check error: $e');
      return PermissionAccess.denied;
    }
  }

  /// Requests notification permission on platforms where runtime permissions apply (Android 13+ / iOS)
  Future<bool> requestNotificationPermission() async => await requestNotifications() == PermissionAccess.granted;

  /// Checks if notification permission is currently granted
  Future<bool> isNotificationPermissionGranted() async => await notificationAccess() == PermissionAccess.granted;

  /// Open app settings if user permanently denied permissions
  Future<bool> openSettings() async {
    final custom = _openSettings;
    if (custom != null) return custom();
    if (kIsWeb) return false;
    return await openAppSettings();
  }
}
