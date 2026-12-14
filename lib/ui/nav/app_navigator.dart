import 'package:flutter/material.dart';

import '../screens/downloads_screen.dart';

/// The app's top navigator, for the things that happen outside any screen,
/// such as the listener tapping a notification.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

/// Opens the Downloads page from anywhere, unless it is already on top.
/// Does nothing before the app has a navigator.
void openDownloadsFromOutside() {
  final navigator = appNavigatorKey.currentState;
  if (navigator == null) return;
  var alreadyOpen = false;
  navigator.popUntil((route) {
    alreadyOpen = route.settings.name == downloadsRouteName;
    return true; // looks at the top page; pops nothing
  });
  if (!alreadyOpen) navigator.push(downloadsRoute());
}
