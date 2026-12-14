import 'package:flutter/material.dart';

/// Gives a bare icon button the words a screen reader reads out, and its tap.
///
/// The icon inside says nothing to TalkBack, so [label] is what is spoken
/// ("Play", "Like"). The picture's own semantics are replaced.
class NamedButton extends StatelessWidget {
  const NamedButton({
    super.key,
    required this.label,
    required this.onTap,
    required this.child,
    this.selected,
  });

  final String label;
  final VoidCallback onTap;
  final Widget child;

  /// For a button that is on or off (liked, shuffle).
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      selected: selected,
      onTap: onTap,
      excludeSemantics: true,
      child: child,
    );
  }
}
