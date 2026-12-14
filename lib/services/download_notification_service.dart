import 'dart:async';
import 'dart:isolate';
import 'dart:ui' show IsolateNameServer;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Color;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../models/song_model.dart';
import 'download_queue.dart';

/// Top-level callback required by `flutter_local_notifications` for background
/// notification actions (Pause, Resume, Cancel, Retry on the notification).
///
/// When the app is alive the action is passed to its main isolate (where the
/// queue is), through a named port; otherwise the queue of this isolate is told.
@pragma('vm:entry-point')
void downloadNotificationActionHandler(NotificationResponse response) {
  final id = response.actionId;
  if (id == null) return;
  final port = IsolateNameServer.lookupPortByName(
    DownloadNotificationService.portName,
  );
  if (port != null) {
    port.send(id);
  } else {
    DownloadNotificationService.runAction(id, DownloadQueue.shared);
  }
}

/// A recorded notification event used during automated testing.
class DownloadNotificationRecord {
  const DownloadNotificationRecord({
    required this.id,
    required this.title,
    required this.body,
    this.done,
    this.total,
    this.ongoing = false,
  });

  final int id;
  final String? title;
  final String? body;
  final int? done;
  final int? total;
  final bool ongoing;
}

/// Manages system notifications for offline song downloads in the phone's
/// notification shade and status bar.
class DownloadNotificationService {
  DownloadNotificationService({
    FlutterLocalNotificationsPlugin? plugin,
    bool isTesting = false,
  }) : _plugin = plugin,
       _isTesting = isTesting;

  /// Global singleton instance.
  static final DownloadNotificationService instance =
      DownloadNotificationService();

  static const String channelId = 'com.music.kuro.channel.downloads.v2';
  static const String channelName = 'KURO Downloads';
  static const String channelDescription =
      'Shows download progress of songs for offline listening';
  static const String completeChannelId =
      'com.music.kuro.channel.downloads.complete.v2';
  static const String completeChannelName = 'KURO Download Completed';
  static const int downloadNotificationId = 1001;
  static const String wrappedChannelId = 'com.music.kuro.channel.wrapped.v1';
  static const String wrappedChannelName = 'KURO Wrapped';
  static const int wrappedNotificationId = 1002;
  static const String wrappedPayloadPrefix = 'wrapped:';
  static const String actionCancelDownload = 'action_cancel_download';
  static const String actionPauseDownload = 'action_pause_download';
  static const String actionResumeDownload = 'action_resume_download';
  static const String actionRetryDownload = 'action_retry_download';

  /// The name the main isolate's port is registered under.
  static const String portName = 'com.music.kuro.download_actions';

  /// Kuro accent color used for tinting notification icons and highlights.
  static const Color notificationAccent = Color(0xFF00E699);

  /// Progress is shown at most this often; Android drops notifications sent
  /// faster, and the last one is the one that matters.
  static const Duration minGap = Duration(milliseconds: 800);

  FlutterLocalNotificationsPlugin? _plugin;
  bool _isTesting;
  bool _isInitialized = false;

  /// Told when the listener taps the notification itself (not one of its
  /// buttons): the app opens the Downloads page.
  VoidCallback? onOpenRequested;

  /// Told when the listener taps a Year Wrapped availability notification.
  void Function(int year)? onOpenWrappedRequested;

  bool _launchedFromNotification = false;
  int? _launchedWrappedYear;

  DownloadQueue? _queue;
  StreamSubscription<DownloadSummary>? _summarySub;
  ReceivePort? _port;
  Timer? _timer;
  DateTime _lastShown = DateTime.fromMillisecondsSinceEpoch(0);

  /// Recorded notifications for verification during automated tests.
  final List<DownloadNotificationRecord> testRecords = [];

  bool get isInitialized => _isInitialized;
  bool get isTesting => _isTesting;

  @visibleForTesting
  set isTesting(bool value) => _isTesting = value;

  @visibleForTesting
  set isInitialized(bool value) => _isInitialized = value;

  /// Does what a notification button asked of [queue].
  static void runAction(String actionId, DownloadQueue queue) {
    switch (actionId) {
      case actionCancelDownload:
        queue.cancelAll();
      case actionPauseDownload:
        queue.pause();
      case actionResumeDownload:
        queue.resume();
      case actionRetryDownload:
        queue.retryFailed();
    }
  }

  /// Initializes local notifications with Android and Darwin (iOS) settings.
  Future<void> initialize({FlutterLocalNotificationsPlugin? plugin}) async {
    if (_isTesting) {
      _isInitialized = true;
      return;
    }
    if (_plugin == null && plugin == null) {
      _plugin = FlutterLocalNotificationsPlugin();
    } else if (plugin != null) {
      _plugin = plugin;
    }

    // Platform guard: local notifications are primarily for mobile devices.
    if (kIsWeb) {
      _isInitialized = true;
      return;
    }

    try {
      const androidSettings = AndroidInitializationSettings(
        'ic_kuro_notification',
      );
      const darwinSettings = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      const initSettings = InitializationSettings(
        android: androidSettings,
        iOS: darwinSettings,
      );

      await _plugin?.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: handleResponse,
        onDidReceiveBackgroundNotificationResponse:
            downloadNotificationActionHandler,
      );
      _isInitialized = true;
      // A tap on the notification may be what started the app.
      final launch = await _plugin?.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        final action = launch?.notificationResponse?.actionId;
        final payload = launch?.notificationResponse?.payload;
        if (action != null && action.isNotEmpty) {
          // A button that started the app is done once the queue is back.
          _launchAction = action;
        } else if (payload != null &&
            payload.startsWith(wrappedPayloadPrefix)) {
          _launchedWrappedYear = int.tryParse(
            payload.substring(wrappedPayloadPrefix.length),
          );
        } else {
          _launchedFromNotification = true;
        }
      }
    } catch (e) {
      debugPrint('[DownloadNotificationService] Init error: $e');
      _isInitialized = false;
    }
  }

  /// The button that started the app (Retry on a closed app), done by
  /// [runLaunchAction].
  String? _launchAction;

  @visibleForTesting
  set launchAction(String? value) => _launchAction = value;

  /// Does what the button that started the app asked, once [queue] has its
  /// songs back from the last run.
  Future<void> runLaunchAction(DownloadQueue queue) async {
    final action = _launchAction;
    if (action == null) return;
    _launchAction = null;
    await queue.whenRestored;
    runAction(action, queue);
  }

  /// True once if the app was started by a tap on the notification itself,
  /// so the first screen can open the Downloads page.
  bool takeLaunchedFromNotification() {
    final launched = _launchedFromNotification;
    _launchedFromNotification = false;
    return launched;
  }

  /// Returns and clears the Wrapped year when the app was cold-launched by a
  /// Year Wrapped notification tap.
  int? takeLaunchedWrappedYear() {
    final year = _launchedWrappedYear;
    _launchedWrappedYear = null;
    return year;
  }

  /// A tap on a button does what the button says; a tap on a notification
  /// itself routes to Wrapped or Downloads.
  @visibleForTesting
  void handleResponse(NotificationResponse response) {
    final id = response.actionId;
    if (id != null && id.isNotEmpty) {
      runAction(id, _queue ?? DownloadQueue.shared);
      return;
    }
    if (response.notificationResponseType ==
        NotificationResponseType.selectedNotification) {
      final payload = response.payload;
      if (payload != null && payload.startsWith(wrappedPayloadPrefix)) {
        final year = int.tryParse(
          payload.substring(wrappedPayloadPrefix.length),
        );
        if (year != null) {
          onOpenWrappedRequested?.call(year);
          return;
        }
      }
      onOpenRequested?.call();
    }
  }

  /// Follows [queue]: shows its progress while it works and how it ended once
  /// it is done. Call once; calling again follows the new queue instead.
  void bind(DownloadQueue queue) {
    unbind();
    _queue = queue;
    queue.addListener(_schedule);
    queue.progressTick.addListener(_schedule);
    _summarySub = queue.finished.listen(_onSummary);
    // Actions pressed while the app is in the background arrive on a port.
    final port = ReceivePort();
    _port = port;
    try {
      IsolateNameServer.removePortNameMapping(portName);
      IsolateNameServer.registerPortWithName(port.sendPort, portName);
    } catch (_) {}
    port.listen((message) {
      if (message is String) runAction(message, queue);
    });
  }

  void unbind() {
    _queue?.removeListener(_schedule);
    _queue?.progressTick.removeListener(_schedule);
    _queue = null;
    unawaited(_summarySub?.cancel());
    _summarySub = null;
    _timer?.cancel();
    _timer = null;
    _port?.close();
    _port = null;
  }

  void _schedule() {
    if (_timer?.isActive ?? false) return;
    final wait = minGap - DateTime.now().difference(_lastShown);
    _timer = Timer(wait.isNegative ? Duration.zero : wait, _pushProgress);
  }

  void _pushProgress() {
    final queue = _queue;
    if (queue == null || !queue.busy) return;
    _lastShown = DateTime.now();
    final current = queue.current;
    unawaited(
      showProgress(
        done: queue.doneCount,
        total: queue.total,
        currentSongTitle: current.isEmpty ? null : current.first.song.title,
        fraction: queue.overallProgress,
        paused: queue.paused,
        failed: queue.failedCount,
        // Nothing is being fetched while paused, so nothing needs the phone
        // kept awake for it.
        keepAlive: !(queue.paused && queue.downloadingCount == 0),
      ),
    );
  }

  void _onSummary(DownloadSummary summary) {
    _timer?.cancel();
    if (summary.cancelled) {
      unawaited(
        showCancelled(saved: summary.saved, playlistTitle: summary.label),
      );
    } else {
      unawaited(
        showComplete(
          saved: summary.saved,
          failed: summary.failed,
          playlistTitle: summary.label,
        ),
      );
    }
  }

  /// Displays live progress in the phone's notification drawer. [fraction] is
  /// how far the whole run is (0..1), counting the songs half fetched.
  Future<void> showProgress({
    required int done,
    required int total,
    String? currentSongTitle,
    double? fraction,
    bool paused = false,
    int failed = 0,
    bool keepAlive = true,
  }) async {
    final title = paused
        ? (total > 1 ? 'Download paused ($done/$total)' : 'Download paused')
        : (total > 1 ? 'Downloading ($done/$total)' : 'Downloading song');
    var body = (currentSongTitle != null && currentSongTitle.isNotEmpty)
        ? currentSongTitle
        : 'Saving for offline listening...';
    if (failed > 0) body = '$body · $failed failed';

    if (_isTesting || _plugin == null) {
      testRecords.add(
        DownloadNotificationRecord(
          id: downloadNotificationId,
          title: title,
          body: body,
          done: done,
          total: total,
          ongoing: true,
        ),
      );
      return;
    }

    // A thousand steps, so the bar moves smoothly inside one song.
    const steps = 1000;
    final overall = fraction ?? (total > 0 ? done / total : 0.0);
    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelDescription,
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      ongoing: true,
      autoCancel: false,
      showProgress: true,
      maxProgress: steps,
      progress: (overall.clamp(0.0, 1.0) * steps).round(),
      indeterminate: false,
      onlyAlertOnce: true,
      icon: 'ic_kuro_notification',
      largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
      color: notificationAccent,
      actions: [
        AndroidNotificationAction(
          paused ? actionResumeDownload : actionPauseDownload,
          paused ? 'Resume' : 'Pause',
          showsUserInterface: false,
          cancelNotification: false,
        ),
        const AndroidNotificationAction(
          actionCancelDownload,
          'Cancel',
          showsUserInterface: false,
          cancelNotification: false,
        ),
      ],
    );

    const darwinDetails = DarwinNotificationDetails(
      presentAlert: false,
      presentBadge: false,
      presentSound: false,
    );

    final details = NotificationDetails(
      android: androidDetails,
      iOS: darwinDetails,
    );

    try {
      if (keepAlive && await _startForeground(title, body, androidDetails)) {
        return;
      }
      if (!keepAlive) await _leaveForeground();
      await _plugin?.show(
        id: downloadNotificationId,
        title: title,
        body: body,
        notificationDetails: details,
      );
    } catch (e) {
      debugPrint('[DownloadNotificationService] showProgress error: $e');
    }
  }

  bool _foreground = false;

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      ?.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  /// Runs the downloads as an Android foreground service (the notification is
  /// the service's), so the phone keeps them going when the app is in the
  /// background. True when this call started it; false when it already runs,
  /// or the phone refused (then the plain notification is used).
  Future<bool> _startForeground(
    String title,
    String body,
    AndroidNotificationDetails details,
  ) async {
    final android = _android;
    if (android == null || _foreground) return false;
    try {
      await android.startForegroundService(
        id: downloadNotificationId,
        title: title,
        body: body,
        notificationDetails: details,
        foregroundServiceTypes: {
          AndroidServiceForegroundType.foregroundServiceTypeDataSync,
        },
      );
      _foreground = true;
      return true;
    } catch (e) {
      debugPrint('[DownloadNotificationService] foreground service: $e');
      return false;
    }
  }

  /// Ends the foreground service; its notification goes with it.
  Future<void> _leaveForeground() async {
    if (!_foreground) return;
    _foreground = false;
    try {
      await _android?.stopForegroundService();
    } catch (e) {
      debugPrint('[DownloadNotificationService] stop foreground: $e');
    }
  }

  /// Displays a completion notification and makes it dismissible.
  /// When a playlist completes, [playlistTitle] can be provided to clearly
  /// alert the user with the playlist name.
  Future<void> showComplete({
    required int saved,
    required List<SongModel> failed,
    String? playlistTitle,
  }) async {
    final bool allOk = failed.isEmpty;
    final String title;
    if (playlistTitle != null && playlistTitle.isNotEmpty) {
      title = allOk ? 'Playlist downloaded' : 'Playlist download finished';
    } else {
      title = allOk ? 'Download complete' : 'Download finished';
    }

    final String body;
    if (playlistTitle != null && playlistTitle.isNotEmpty) {
      if (allOk) {
        body = saved == 1
            ? '"$playlistTitle" (1 song) is ready offline'
            : '"$playlistTitle" ($saved songs) is ready offline';
      } else {
        body = '$saved saved from "$playlistTitle", ${failed.length} failed';
      }
    } else {
      if (allOk) {
        body = saved == 1
            ? '1 song saved offline'
            : '$saved songs saved offline';
      } else {
        body = saved > 0
            ? '$saved saved, ${failed.length} failed'
            : 'Download failed for all songs';
      }
    }

    if (_isTesting || _plugin == null) {
      testRecords.add(
        DownloadNotificationRecord(
          id: downloadNotificationId,
          title: title,
          body: body,
          done: saved,
          total: saved + failed.length,
          ongoing: false,
        ),
      );
      return;
    }

    final androidDetails = AndroidNotificationDetails(
      completeChannelId,
      completeChannelName,
      channelDescription: 'Alerts when song or playlist downloads complete',
      importance: Importance.high,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
      ongoing: false,
      autoCancel: true,
      showProgress: false,
      icon: 'ic_kuro_notification',
      largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
      color: notificationAccent,
      actions: allOk
          ? null
          : [
              AndroidNotificationAction(
                actionRetryDownload,
                failed.length == 1
                    ? 'Retry 1 failed'
                    : 'Retry ${failed.length} failed',
                // Opens the app and runs in it: the failed songs are in its
                // memory, which a button handled in the background cannot reach
                // (and after the app was closed there is nothing to retry there).
                showsUserInterface: true,
                cancelNotification: true,
              ),
            ],
    );

    const darwinDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    final details = NotificationDetails(
      android: androidDetails,
      iOS: darwinDetails,
    );

    try {
      await _leaveForeground();
      await _plugin?.show(
        id: downloadNotificationId,
        title: title,
        body: body,
        notificationDetails: details,
      );
    } catch (e) {
      debugPrint('[DownloadNotificationService] showComplete error: $e');
    }
  }

  /// Displays a cancellation summary in the phone's notification drawer.
  Future<void> showCancelled({
    required int saved,
    String? playlistTitle,
  }) async {
    final String title = (playlistTitle != null && playlistTitle.isNotEmpty)
        ? 'Playlist download cancelled'
        : 'Download cancelled';
    final body = saved == 1
        ? '1 song saved'
        : (saved > 1 ? '$saved songs saved' : 'No songs saved');

    if (_isTesting || _plugin == null) {
      testRecords.add(
        DownloadNotificationRecord(
          id: downloadNotificationId,
          title: title,
          body: body,
          done: saved,
          ongoing: false,
        ),
      );
      return;
    }

    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelDescription,
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      ongoing: false,
      autoCancel: true,
      showProgress: false,
      icon: 'ic_kuro_notification',
      largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
      color: notificationAccent,
    );

    const darwinDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: false,
      presentSound: false,
    );

    final details = NotificationDetails(
      android: androidDetails,
      iOS: darwinDetails,
    );

    try {
      await _leaveForeground();
      await _plugin?.show(
        id: downloadNotificationId,
        title: title,
        body: body,
        notificationDetails: details,
      );
    } catch (e) {
      debugPrint('[DownloadNotificationService] showCancelled error: $e');
    }
  }

  /// Dismisses / clears the download notification immediately.
  Future<void> dismiss() async {
    if (_isTesting || _plugin == null) {
      testRecords.clear();
      return;
    }
    try {
      await _leaveForeground();
      await _plugin?.cancel(id: downloadNotificationId);
    } catch (e) {
      debugPrint('[DownloadNotificationService] dismiss error: $e');
    }
  }

  /// Displays a one-time annual notification when the listener's Year Wrapped
  /// is ready to explore.
  Future<bool> showWrappedReady({required int year, String? topArtist}) async {
    final title = 'Your $year KURO Wrapped is ready';
    final body = (topArtist != null && topArtist.isNotEmpty)
        ? 'Revisit your soundtrack with $topArtist and more.'
        : 'Tap to dive into your year in sound.';

    if (_isTesting || _plugin == null) {
      testRecords.add(
        DownloadNotificationRecord(
          id: wrappedNotificationId,
          title: title,
          body: body,
          ongoing: false,
        ),
      );
      return true;
    }

    const androidDetails = AndroidNotificationDetails(
      wrappedChannelId,
      wrappedChannelName,
      channelDescription:
          'Notifies you once a year when your Year Wrapped story is available',
      importance: Importance.high,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
      ongoing: false,
      autoCancel: true,
      showProgress: false,
      icon: 'ic_kuro_notification',
      largeIcon: DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
      color: notificationAccent,
    );

    const darwinDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    const details = NotificationDetails(
      android: androidDetails,
      iOS: darwinDetails,
    );

    try {
      await _plugin?.show(
        id: wrappedNotificationId,
        title: title,
        body: body,
        notificationDetails: details,
        payload: '$wrappedPayloadPrefix$year',
      );
      return true;
    } catch (e) {
      debugPrint('[DownloadNotificationService] showWrappedReady error: $e');
      return false;
    }
  }
}
