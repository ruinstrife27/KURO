import 'package:flutter/material.dart';

/// On a screen wider than [maxWidth] (a tablet turned sideways, a desktop
/// window) the app is drawn in a centred column of that width, so rows and
/// cards do not stretch across the whole screen. Narrower screens are not
/// touched at all.
///
/// Everything below sees the narrower width, so layouts that read the screen
/// size adapt to the column and not to the full screen.
class WideScreenFrame extends StatelessWidget {
  const WideScreenFrame({
    super.key,
    required this.child,
    this.maxWidth = defaultMaxWidth,
  });

  final Widget child;
  final double maxWidth;

  /// Wide enough for five columns of tiles, narrow enough to read.
  static const double defaultMaxWidth = 1040;

  /// The width the app is drawn at on a screen [screenWidth] wide.
  static double widthFor(double screenWidth, {double max = defaultMaxWidth}) =>
      screenWidth > max ? max : screenWidth;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    if (media.size.width <= maxWidth) return child;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: maxWidth,
          child: MediaQuery(
            data: media.copyWith(size: Size(maxWidth, media.size.height)),
            child: child,
          ),
        ),
      ),
    );
  }
}
