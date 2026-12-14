import 'package:flutter/foundation.dart';

import '../services/permission_service.dart';

/// What the permissions page and Settings show: whether notifications are
/// allowed, and what pressing their button does. Owned by the screen showing
/// it (not an app-wide provider), and refreshed when the listener comes back
/// from the phone's settings.
class PermissionsState extends ChangeNotifier {
  PermissionsState({PermissionService? service}) : _service = service ?? PermissionService();

  final PermissionService _service;
  bool _disposed = false;
  bool _asked = false;

  PermissionAccess _notifications = PermissionAccess.denied;
  bool _loaded = false;
  bool _busy = false;

  PermissionAccess get notifications => _notifications;
  bool get notificationsOn => _notifications == PermissionAccess.granted;

  /// False until the first check has answered.
  bool get loaded => _loaded;

  /// True while a dialog or check is in progress.
  bool get busy => _busy;

  /// True when pressing the button can only send the listener to the phone's
  /// settings: refused for good, or asked once already and still not allowed.
  bool get needsSettings => !notificationsOn && (_notifications == PermissionAccess.blocked || _asked);

  Future<void> refresh() async {
    final access = await _service.notificationAccess();
    if (_disposed) return;
    _notifications = access;
    _loaded = true;
    notifyListeners();
  }

  /// Asks for notifications, or opens the phone's settings when asking can no
  /// longer help. Returns whether notifications are on afterwards.
  Future<bool> allowNotifications() async {
    if (_busy) return notificationsOn;
    if (notificationsOn) return true;
    _busy = true;
    notifyListeners();
    try {
      if (needsSettings) {
        await _service.openSettings();
        return false;
      }
      final access = await _service.requestNotifications();
      if (_disposed) return false;
      _notifications = access;
      _asked = true;
      _loaded = true;
      return notificationsOn;
    } finally {
      if (!_disposed) {
        _busy = false;
        notifyListeners();
      }
    }
  }

  Future<void> openSettings() async {
    await _service.openSettings();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
